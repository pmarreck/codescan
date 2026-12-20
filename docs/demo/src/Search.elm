module Search exposing (State(..), receive, validate)

import Json.Decode as D


type State
    = Editing
    | Running Int
    | Failed String
    | Ranked (List Float)


validate : String -> String -> Result String ( String, Int )
validate input limit =
    let
        query : String
        query =
            String.trim input
    in
    if String.isEmpty query then
        Err "Enter a name or some code to search."

    else if String.length input > 128 || List.length (String.words query) > 64 then
        Err "Use at most 128 characters and 64 words."

    else
        case String.toInt limit of
            Just n ->
                if n >= 1 && n <= 7 then
                    Ok ( query, n )

                else
                    Err "Choose a result limit from 1 to 7."

            Nothing ->
                Err "Use a whole number from 1 to 7."


receive : State -> D.Value -> State
receive state value =
    case state of
        Running request ->
            case D.decodeValue (D.field "id" D.int) value of
                Ok reply ->
                    if reply == request then
                        decodeScores value

                    else
                        state

                Err _ ->
                    Failed "Missing search ID. Try searching again."

        _ ->
            state


decodeScores : D.Value -> State
decodeScores value =
    case D.decodeValue (D.field "scores" (D.list D.float)) value of
        Ok scores ->
            if List.length scores == 7 && List.all (\x -> x >= 0 && x <= 1) scores then
                Ranked scores

            else
                Failed "Invalid field scores. Try searching again."

        Err _ ->
            Failed "The field matcher failed. Check WebAssembly support or use the recorded searches below."
