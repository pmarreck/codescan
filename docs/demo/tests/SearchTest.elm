module SearchTest exposing (suite)

import Expect
import Json.Encode as E
import Search exposing (State(..))
import Test exposing (Test, describe, test)


reply : Int -> List Float -> E.Value
reply id scores =
    E.object [ ( "id", E.int id ), ( "scores", E.list E.float scores ) ]


suite : Test
suite =
    describe "Live searches"
        [ test "custom query and top" <|
            \_ -> Search.validate " refundTotal " "2" |> Expect.equal (Ok ( "refundTotal", 2 ))
        , test "reject blank, oversized and invalid limits" <|
            \_ ->
                [ ( " ", "3" ), ( String.repeat 129 "a", "1" ), ( "a", "8" ), ( "a", "0" ), ( "a", "2.1" ) ]
                    |> List.map (\( q, n ) -> Search.validate q n |> Result.toMaybe)
                    |> Expect.equal (List.repeat 5 Nothing)
        , test "older answers cannot replace a later search" <|
            \_ -> Search.receive (Running 2) (reply 1 []) |> Expect.equal (Running 2)
        , test "editing cancels outstanding results" <|
            \_ -> Search.receive Editing (reply 1 []) |> Expect.equal Editing
        , test "reject malformed responses" <|
            \_ ->
                [ E.null, reply 3 [], reply 3 (List.repeat 7 1.1) ]
                    |> List.map (Search.receive (Running 3))
                    |> List.all failed
                    |> Expect.equal True
        , test "valid result after error" <|
            \_ ->
                Search.receive (Running 4) (reply 4 (List.repeat 7 0.4))
                    |> Expect.equal (Ranked (List.repeat 7 0.4))
        ]


failed : State -> Bool
failed state =
    case state of
        Failed _ ->
            True

        _ ->
            False
