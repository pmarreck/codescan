port module Main exposing (Model, Msg, main)

import Browser
import Browser.Dom
import Html exposing (Html, a, article, button, code, details, div, form, h2, h3, input, label, li, nav, ol, p, pre, section, span, summary, text)
import Html.Attributes exposing (attribute, class, disabled, for, href, id, maxlength, type_, value)
import Html.Events exposing (onClick, onInput, onSubmit)
import Html.Keyed
import Json.Decode as D
import Search exposing (State(..))
import Task


type alias Sample =
    { symbol : String, code : String, location : String, link : String }


type alias Hit =
    { sample : Sample, score : String }


type alias Topic =
    { id : String, label : String, query : String, vector : List Hit, lexical : List Hit }


type alias Flags =
    { hash : String, samples : String }


type alias Data =
    { topics : List Topic, corpus : List Sample }


samples : D.Decoder Data
samples =
    let
        field : String -> D.Decoder String
        field name =
            D.field name D.string

        sample : D.Decoder Sample
        sample =
            D.map4 Sample (field "symbol") (field "code") (field "location") (field "link")

        hits : D.Decoder (List Hit)
        hits =
            D.list (D.map2 Hit (D.field "sample" sample) (field "score"))

        topic : D.Decoder Topic
        topic =
            D.map5 Topic (field "id") (field "label") (field "query") (D.field "vector" hits) (D.field "lexical" hits)
    in
    D.map2 Data (D.field "topics" (D.list topic)) (D.field "corpus" (D.list sample))


port request : { id : Int, query : String, corpus : List Sample } -> Cmd msg


port response : (D.Value -> msg) -> Sub msg


port route : (String -> msg) -> Sub msg


port title : String -> Cmd msg


port resetRoute : () -> Cmd msg


type Mode
    = Semantic
    | Keyword


type alias Workbench =
    { data : Data
    , topic : Topic
    , mode : Mode
    , query : String
    , limit : String
    , serial : Int
    , state : State
    }


type Model
    = InvalidSamples
    | Ready Workbench


type Msg
    = Edit String
    | Limit String
    | Submit
    | Example String
    | Answer D.Value
    | Route String
    | Reset
    | Focused


main : Program D.Value Model Msg
main =
    Browser.element
        { init = init
        , view = view
        , update = update
        , subscriptions = \_ -> Sub.batch [ response Answer, route Route ]
        }


init : D.Value -> ( Model, Cmd Msg )
init raw =
    case D.decodeValue (D.map2 Flags (D.field "hash" D.string) (D.field "samples" D.string)) raw of
        Ok flags ->
            load flags

        Err _ ->
            ( InvalidSamples, Cmd.none )


load : Flags -> ( Model, Cmd Msg )
load flags =
    case D.decodeString samples flags.samples of
        Ok ({ topics, corpus } as data) ->
            case topics of
                first :: _ ->
                    if List.length corpus == 7 then
                        start flags.hash { data = data, topic = first, mode = Semantic, query = "", limit = "", serial = 0, state = Editing }

                    else
                        ( InvalidSamples, Cmd.none )

                [] ->
                    ( InvalidSamples, Cmd.none )

        Err _ ->
            ( InvalidSamples, Cmd.none )


start : String -> Workbench -> ( Model, Cmd Msg )
start hash model =
    let
        selected : Workbench
        selected =
            select hash model

        ( next, cmd ) =
            submit { selected | query = "postage", limit = "3" }
    in
    ( next, Cmd.batch [ cmd, pageTitle selected ] )


pageTitle : Workbench -> Cmd Msg
pageTitle model =
    title ("Codescan · " ++ model.topic.label ++ " · " ++ key model.mode)


key : Mode -> String
key mode =
    case mode of
        Semantic ->
            "vector"

        Keyword ->
            "lexical"


destination : Topic -> Mode -> String
destination topic mode =
    topic.id ++ "-" ++ key mode


select : String -> Workbench -> Workbench
select hash model =
    let
        matches : Topic -> List ( Topic, Mode )
        matches topic =
            [ Semantic, Keyword ]
                |> List.filter (\mode -> hash == "#" ++ destination topic mode)
                |> List.map (Tuple.pair topic)
    in
    case List.concatMap matches model.data.topics of
        ( topic, mode ) :: _ ->
            { model | topic = topic, mode = mode }

        [] ->
            { model | topic = List.head model.data.topics |> Maybe.withDefault model.topic, mode = Semantic }


submit : Workbench -> ( Model, Cmd Msg )
submit model =
    case Search.validate model.query model.limit of
        Err why ->
            ( Ready { model | state = Failed why }, Cmd.none )

        Ok ( query, _ ) ->
            let
                serial : Int
                serial =
                    model.serial + 1
            in
            ( Ready { model | serial = serial, state = Running serial }
            , request { id = serial, query = query, corpus = model.data.corpus }
            )


update : Msg -> Model -> ( Model, Cmd Msg )
update msg current =
    case current of
        InvalidSamples ->
            ( current, Cmd.none )

        Ready model ->
            case msg of
                Edit query ->
                    ( Ready { model | query = query, state = Editing }, Cmd.none )

                Limit limit ->
                    ( Ready { model | limit = limit, state = Editing }, Cmd.none )

                Submit ->
                    submit model

                Example query ->
                    let
                        ( next, cmd ) =
                            submit { model | query = query }
                    in
                    ( next, Cmd.batch [ cmd, Task.attempt (always Focused) (Browser.Dom.focus "query") ] )

                Answer reply ->
                    ( Ready { model | state = Search.receive model.state reply }, Cmd.none )

                Route hash ->
                    let
                        selected : Workbench
                        selected =
                            select hash model
                    in
                    ( Ready selected, pageTitle selected )

                Reset ->
                    let
                        ( next, cmd ) =
                            start "" model
                    in
                    ( next, Cmd.batch [ cmd, resetRoute (), Task.attempt (always Focused) (Browser.Dom.focus "query") ] )

                Focused ->
                    ( current, Cmd.none )


view : Model -> Html Msg
view current =
    case current of
        InvalidSamples ->
            div [ attribute "role" "alert" ] [ text "The sample shop could not load. Reload or open this page without scripts to read the recorded examples." ]

        Ready model ->
            div [ id "workbench" ]
                [ div [ class "workbench live" ] [ controls model, results model ]
                , recordings model
                ]


controls : Workbench -> Html Msg
controls model =
    section [ class "questions" ]
        [ div [ class "bar" ]
            [ span [ class "kicker" ] [ text "Live · sample shop" ]
            , button [ id "reset", onClick Reset ] [ text "Reset ↺" ]
            ]
        , h2 [] [ text "Search seven functions" ]
        , p [] [ text "Match names, signatures and code with Codescan’s field scorer. Runs locally without SQLite ranking or an embedding model." ]
        , form [ onSubmit Submit ]
            [ label [ for "query" ] [ text "Search terms" ]
            , label [ for "limit" ] [ text "--top" ]
            , input [ id "query", type_ "search", maxlength 128, value model.query, onInput Edit ] []
            , input [ id "limit", attribute "inputmode" "numeric", maxlength 2, value model.limit, onInput Limit ] []
            , button [ class "submit", type_ "submit", disabled (isRunning model.state) ] [ text "Search →" ]
            ]
        , div [ class "presets" ] (List.map preset [ "discount", "failed_attempts", "delivery" ])
        , details []
            [ summary [] [ text "What can I search?" ]
            , p [] [ text "Try part of a name, a camelCase spelling or a word from a function body. Use up to 128 characters, 64 words and 1–7 results. The full CLI also searches an index, so rankings can differ." ]
            ]
        ]


isRunning : State -> Bool
isRunning state =
    case state of
        Running _ ->
            True

        _ ->
            False


preset : String -> Html Msg
preset query =
    button [ onClick (Example query) ] [ text query ]


results : Workbench -> Html Msg
results model =
    section [ class "results", attribute "aria-live" "polite", id "live-results" ]
        (case model.state of
            Editing ->
                [ p [] [ text "Press Enter or Search to run this query." ] ]

            Failed why ->
                [ p [ attribute "role" "alert" ] [ text why ] ]

            Running _ ->
                [ p [] [ text "Scoring…" ] ]

            Ranked scores ->
                let
                    hits : List Hit
                    hits =
                        List.map2 Tuple.pair scores model.data.corpus
                            |> List.filter (\( score, _ ) -> score > 0)
                            |> List.sortBy (\( score, _ ) -> -score)
                            |> List.take (String.toInt model.limit |> Maybe.withDefault 0)
                            |> List.map (\( score, sample ) -> Hit sample (formatScore score ++ " · field"))
                in
                [ div [ class "bar" ] [ text "Field matches", text (count hits ++ " · complete") ]
                , if List.isEmpty hits then
                    p [ class "empty" ] [ text "No field matches. Try a shorter term or another spelling." ]

                  else
                    ol [] (List.indexedMap row hits)
                , p [ class "note" ] [ text "Compare with the full CLI in the sample shop:" ]
                , pre [] [ text ("codescan search '" ++ String.replace "'" "'\\''" (String.trim model.query) ++ "' --mode lexical --top " ++ model.limit) ]
                ]
        )


formatScore : Float -> String
formatScore score =
    let
        digits : String
        digits =
            round (1000 * score) |> String.fromInt |> String.padLeft 4 '0'
    in
    String.left 1 digits ++ "." ++ String.right 3 digits


count : List Hit -> String
count hits =
    if List.length hits == 1 then
        "1 match"

    else
        String.fromInt (List.length hits) ++ " matches"


row : Int -> Hit -> Html Msg
row index hit =
    li [ attribute "data-symbol" hit.sample.symbol ]
        [ div [ class "location" ]
            [ span [ class "rank" ] [ text ("0" ++ String.fromInt (index + 1)) ]
            , a [ href hit.sample.link ] [ text hit.sample.location ]
            , span [ class "score" ] [ text hit.score ]
            ]
        , pre [] [ code [] [ text hit.sample.code ] ]
        ]


recordings : Workbench -> Html Msg
recordings model =
    let
        topic : Topic
        topic =
            model.topic

        routeId : String
        routeId =
            destination topic model.mode

        hits : List Hit
        hits =
            case model.mode of
                Semantic ->
                    topic.vector

                Keyword ->
                    topic.lexical

        question : Topic -> Html Msg
        question item =
            a (href ("#" ++ destination item model.mode) :: attribute "data-topic" item.id :: active (item.id == topic.id))
                [ text (item.query ++ "?"), span [ attribute "aria-hidden" "true" ] [ text "↗" ] ]

        tab : Mode -> String -> Html Msg
        tab mode caption =
            a (href ("#" ++ destination topic mode) :: active (mode == model.mode)) [ text caption ]
    in
    div [ class "workbench recorded" ]
        [ section [ class "questions" ]
            [ span [ class "kicker" ] [ text "Recorded · full CLI" ]
            , h2 [] [ text "What are you looking for?" ]
            , p [] [ text "Compare semantic and keyword results from the same three Python files." ]
            , nav [ attribute "aria-label" "Choose a question" ] (List.map question model.data.topics)
            , button [ onClick (Example topic.query) ] [ text "Run this question in the field scorer ↑" ]
            ]
        , section [ class "results", attribute "aria-label" "Recorded results" ]
            [ p [ attribute "aria-live" "polite", class "sr" ] [ text (topic.label ++ " · " ++ key model.mode ++ ": " ++ count hits) ]
            , article [ id routeId ]
                [ h3 [] [ text topic.query ]
                , div [ class "bar" ]
                    [ nav [ attribute "aria-label" "Search mode" ] [ tab Semantic "Semantic", tab Keyword "Keyword" ]
                    , span [] [ text (count hits ++ " · top 3") ]
                    ]
                , if List.isEmpty hits then
                    p [ class "empty" ] [ text "No keyword matches. Try Semantic to see where sign-in attempts are checked." ]

                  else
                    ol [] (List.indexedMap row hits)
                , Html.Keyed.node "div"
                    []
                    [ ( routeId
                      , details []
                            [ summary [] [ text "Run this search with Codescan" ]
                            , pre [] [ text ("codescan search \"" ++ topic.query ++ "\" --mode " ++ key model.mode ++ " --top 3") ]
                            ]
                      )
                    ]
                ]
            ]
        ]


active : Bool -> List (Html.Attribute Msg)
active selected =
    if selected then
        [ attribute "aria-current" "true" ]

    else
        []
