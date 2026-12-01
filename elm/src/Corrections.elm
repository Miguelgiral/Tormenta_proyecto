port module Corrections exposing (main)

-- HAL-028: página de correcciones, revisiones y custodia.
-- Permite registrar una corrección (sin alterar la evidencia original),
-- ver las revisiones publicadas con las correcciones que las componen y
-- reconstruir una respuesta histórica reejecutando su cálculo.

import Browser
import Html exposing (Html, button, div, form, h1, h2, h3, input, label, li, p, text, ul)
import Html.Attributes exposing (class, disabled, placeholder, type_, value)
import Html.Events exposing (onClick, onInput, onSubmit)
import Http
import Json.Decode as D
import Json.Encode as E


port storeSession : E.Value -> Cmd msg


type alias Session =
    { id : String
    , name : String
    , token : String
    }


type alias Correction =
    { correctionId : Int
    , agency : String
    , reason : String
    , target : String
    }


type alias Revision =
    { revisionId : String
    , label : String
    , integrationId : Int
    , view : String
    , seal : String
    , corrections : List Correction
    }


type alias Reconstruction =
    { queryId : String
    , reproduced : Bool
    }


type alias Model =
    { session : Maybe Session
    , integration : String
    , agency : String
    , reason : String
    , reader : String
    , offset : String
    , queryId : String
    , revisions : List Revision
    , reconstruction : Maybe Reconstruction
    , message : Maybe String
    , busy : Bool
    }


type Msg
    = SetIntegration String
    | SetAgency String
    | SetReason String
    | SetReader String
    | SetOffset String
    | SetQueryId String
    | SubmitCorrection
    | PublishOriginal
    | LoadRevisions
    | SubmitReconstruction
    | CorrectionDone (Result Http.Error String)
    | RevisionsLoaded (Result Http.Error (List Revision))
    | Reconstructed (Result Http.Error Reconstruction)


main : Program (Maybe Session) Model Msg
main =
    Browser.element
        { init = init
        , update = update
        , view = view
        , subscriptions = \_ -> Sub.none
        }


init : Maybe Session -> ( Model, Cmd Msg )
init session =
    let
        model =
            { session = session
            , integration = "1"
            , agency = ""
            , reason = ""
            , reader = "P7"
            , offset = "-90"
            , queryId = ""
            , revisions = []
            , reconstruction = Nothing
            , message = Nothing
            , busy = False
            }
    in
    ( model, loadRevisions model )


send :
    Model
    -> String
    -> String
    -> Http.Body
    -> D.Decoder a
    -> (Result Http.Error a -> Msg)
    -> Cmd Msg
send model method url body decoder toMsg =
    Http.request
        { method = method
        , headers =
            case model.session of
                Just session ->
                    [ Http.header "Authorization" ("Bearer " ++ session.token) ]

                Nothing ->
                    []
        , url = url
        , body = body
        , expect = Http.expectJson toMsg decoder
        , timeout = Just 15000
        , tracker = Nothing
        }


loadRevisions : Model -> Cmd Msg
loadRevisions model =
    send model "GET" "/api/revisions" Http.emptyBody
        (D.field "revisions" (D.list revisionDecoder))
        RevisionsLoaded


correctionDecoder : D.Decoder Correction
correctionDecoder =
    D.map4 Correction
        (D.field "correction_id" D.int)
        (D.field "agency" D.string)
        (D.field "reason" D.string)
        (D.field "target" D.string)


revisionDecoder : D.Decoder Revision
revisionDecoder =
    D.map6 Revision
        (D.field "revision_id" D.string)
        (D.field "label" D.string)
        (D.field "integration_id" D.int)
        (D.field "view" D.string)
        (D.field "seal" D.string)
        (D.field "corrections" (D.list correctionDecoder))


reconstructionDecoder : D.Decoder Reconstruction
reconstructionDecoder =
    D.map2 Reconstruction
        (D.field "query_id" D.string)
        (D.field "reproduced" D.bool)


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        SetIntegration value ->
            ( { model | integration = value }, Cmd.none )

        SetAgency value ->
            ( { model | agency = value }, Cmd.none )

        SetReason value ->
            ( { model | reason = value }, Cmd.none )

        SetReader value ->
            ( { model | reader = value }, Cmd.none )

        SetOffset value ->
            ( { model | offset = value }, Cmd.none )

        SetQueryId value ->
            ( { model | queryId = value }, Cmd.none )

        SubmitCorrection ->
            case ( String.toInt model.integration, String.toInt model.offset ) of
                ( Just integration, Just offset ) ->
                    ( { model | busy = True, message = Nothing }
                    , send model "POST" "/api/corrections" (correctionBody integration offset model)
                        (D.field "revision_id" D.string)
                        CorrectionDone
                    )

                _ ->
                    ( { model | message = Just "Integración y desfase deben ser números enteros." }
                    , Cmd.none
                    )

        PublishOriginal ->
            case String.toInt model.integration of
                Just integration ->
                    ( { model | busy = True, message = Nothing }
                    , send model "POST" "/api/revisions/original"
                        (Http.jsonBody (E.object [ ( "integration_id", E.int integration ) ]))
                        (D.field "revision_id" D.string)
                        CorrectionDone
                    )

                Nothing ->
                    ( { model | message = Just "La integración debe ser un número." }, Cmd.none )

        LoadRevisions ->
            ( { model | busy = True }, loadRevisions model )

        SubmitReconstruction ->
            ( { model | busy = True, reconstruction = Nothing, message = Nothing }
            , send model "POST" "/api/reconstruct"
                (Http.jsonBody (E.object [ ( "query_id", E.string model.queryId ) ]))
                reconstructionDecoder
                Reconstructed
            )

        CorrectionDone (Ok revisionId) ->
            ( { model | busy = False, message = Just ("Revisión publicada: " ++ revisionId) }
            , loadRevisions model
            )

        CorrectionDone (Err problem) ->
            ( { model | busy = False, message = Just (httpError problem) }, Cmd.none )

        RevisionsLoaded (Ok revisions) ->
            ( { model | busy = False, revisions = revisions }, Cmd.none )

        RevisionsLoaded (Err problem) ->
            ( { model | busy = False, message = Just (httpError problem) }, Cmd.none )

        Reconstructed (Ok result) ->
            ( { model | busy = False, reconstruction = Just result }, Cmd.none )

        Reconstructed (Err problem) ->
            ( { model | busy = False, message = Just (httpError problem) }, Cmd.none )


correctionBody : Int -> Int -> Model -> Http.Body
correctionBody integration offset model =
    Http.jsonBody
        (E.object
            [ ( "integration_id", E.int integration )
            , ( "agency", E.string model.agency )
            , ( "reason", E.string model.reason )
            , ( "target", E.string "reloj_lector" )
            , ( "application"
              , E.object
                    [ ( "lector", E.string model.reader )
                    , ( "desfase_segundos", E.int offset )
                    ]
              )
            ]
        )


httpError : Http.Error -> String
httpError problem =
    case problem of
        Http.BadStatus 401 ->
            "La sesión venció. Crea otra sesión en la página principal."

        Http.BadStatus code ->
            "El servidor respondió con el código " ++ String.fromInt code ++ "."

        Http.Timeout ->
            "La operación tardó demasiado."

        Http.NetworkError ->
            "No se pudo contactar al servidor."

        _ ->
            "La solicitud no se pudo completar."


view : Model -> Html Msg
view model =
    div [ class "pagina" ]
        [ h1 [] [ text "Correcciones y custodia" ]
        , viewMessage model
        , viewCorrectionForm model
        , viewReconstruction model
        , viewRevisions model
        ]


viewMessage : Model -> Html Msg
viewMessage model =
    case model.message of
        Just message ->
            p [ class "aviso" ] [ text message ]

        Nothing ->
            text ""


viewCorrectionForm : Model -> Html Msg
viewCorrectionForm model =
    div [ class "tarjeta" ]
        [ h2 [] [ text "Registrar corrección de reloj" ]
        , p []
            [ text
                ("La corrección se guarda aparte y crea una vista corregida. "
                    ++ "La evidencia original no se modifica."
                )
            ]
        , form [ onSubmit SubmitCorrection ]
            [ field "Integración original" "1" model.integration SetIntegration
            , field "Agencia" "AARI" model.agency SetAgency
            , field "Motivo" "Reloj del lector P7 desfasado" model.reason SetReason
            , field "Lector" "P7" model.reader SetReader
            , field "Desfase (segundos)" "-90" model.offset SetOffset
            , div [ class "acciones" ]
                [ button [ type_ "submit", disabled model.busy ]
                    [ text "Aplicar corrección" ]
                , button
                    [ type_ "button", onClick PublishOriginal, disabled model.busy ]
                    [ text "Publicar vista original" ]
                ]
            ]
        ]


viewReconstruction : Model -> Html Msg
viewReconstruction model =
    div [ class "tarjeta" ]
        [ h2 [] [ text "Reconstruir respuesta histórica" ]
        , p []
            [ text
                ("Vuelve a ejecutar una consulta ya respondida sobre la misma "
                    ++ "instantánea y comprueba si el motor reproduce la conclusión."
                )
            ]
        , form [ onSubmit SubmitReconstruction ]
            [ field "Identificador de consulta (UUID)" "" model.queryId SetQueryId
            , div [ class "acciones" ]
                [ button [ type_ "submit", disabled (model.busy || model.queryId == "") ]
                    [ text "Reconstruir" ]
                ]
            ]
        , case model.reconstruction of
            Just result ->
                p [ class "resultado" ]
                    [ text
                        (if result.reproduced then
                            "El motor reprodujo exactamente la conclusión histórica."

                         else
                            "El motor no reprodujo la conclusión; se conserva la respuesta original."
                        )
                    ]

            Nothing ->
                text ""
        ]


viewRevisions : Model -> Html Msg
viewRevisions model =
    div [ class "tarjeta" ]
        [ h2 [] [ text "Revisiones publicadas" ]
        , button [ onClick LoadRevisions, disabled model.busy ] [ text "Actualizar" ]
        , if List.isEmpty model.revisions then
            p [] [ text "Todavía no hay revisiones publicadas." ]

          else
            ul [ class "revisiones" ] (List.map viewRevision model.revisions)
        ]


viewRevision : Revision -> Html Msg
viewRevision revision =
    li [ class "revision" ]
        [ h3 []
            [ text
                (viewLabel revision.view
                    ++ " · integración "
                    ++ String.fromInt revision.integrationId
                )
            ]
        , p [ class "sello" ] [ text ("Sello: " ++ String.left 16 revision.seal ++ "…") ]
        , if List.isEmpty revision.corrections then
            p [] [ text "Sin correcciones (vista original)." ]

          else
            ul [] (List.map viewCorrection revision.corrections)
        ]


viewCorrection : Correction -> Html Msg
viewCorrection correction =
    li []
        [ text
            (correction.agency
                ++ ": "
                ++ correction.reason
                ++ " ("
                ++ correction.target
                ++ ")"
            )
        ]


viewLabel : String -> String
viewLabel view_ =
    if view_ == "corrected" then
        "Vista corregida"

    else
        "Vista original"


field : String -> String -> String -> (String -> Msg) -> Html Msg
field title hint current toMsg =
    label [ class "campo" ]
        [ text title
        , input
            [ type_ "text"
            , placeholder hint
            , value current
            , onInput toMsg
            ]
            []
        ]
