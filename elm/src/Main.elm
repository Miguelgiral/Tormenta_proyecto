module Main exposing (main)

import Browser
import EventDetails
import Html exposing (Html, button, div, form, h1, h2, h3, input, label, li, option, p, pre, select, table, tbody, td, text, th, thead, tr, ul)
import Html.Attributes exposing (class, disabled, max, min, placeholder, selected, type_, value)
import Html.Events exposing (onClick, onInput, onSubmit)
import Http
import Json.Decode as Decode
import Json.Encode as Encode


type alias Integration =
    { id : Int
    , referenceVersion : Int
    }


type alias Event =
    { id : String
    , kind : String
    , start : Maybe String
    , precision : String
    , originalTime : Maybe String
    , details : Encode.Value
    }


type alias Answer =
    { queryId : String
    , revision : String
    , outcome : String
    , findings : Encode.Value
    , evidence : List String
    , assumptions : List String
    , limitations : List String
    }


type alias Model =
    { integrations : List Integration
    , selectedId : Maybe Int
    , events : List Event
    , loading : Bool
    , problem : Maybe String
    , search : String
    , routeFrom : String
    , routeTo : String
    , seconds : String
    , querying : Bool
    , queryProblem : Maybe String
    , answer : Maybe Answer
    , generation : Int
    }


type Msg
    = GotIntegrations (Result Http.Error (List Integration))
    | SelectIntegration String
    | GotTimeline Int (Result Http.Error (List Event))
    | ChangeSearch String
    | Refresh
    | ChangeFrom String
    | ChangeTo String
    | ChangeSeconds String
    | SubmitQuery
    | GotAnswer Int Int (Result Http.Error Answer)


main : Program () Model Msg
main =
    Browser.element
        { init = init
        , update = update
        , view = view
        , subscriptions = \_ -> Sub.none
        }


init : () -> ( Model, Cmd Msg )
init _ =
    ( { integrations = []
      , selectedId = Nothing
      , events = []
      , loading = True
      , problem = Nothing
      , search = ""
      , routeFrom = "COM"
      , routeTo = "GEN"
      , seconds = "240"
      , querying = False
      , queryProblem = Nothing
      , answer = Nothing
      , generation = 0
      }
    , loadIntegrations
    )


loadIntegrations : Cmd Msg
loadIntegrations =
    Http.get
        { url = "/api/integrations"
        , expect =
            Http.expectJson GotIntegrations
                (Decode.field "integrations"
                    (Decode.list integrationDecoder)
                )
        }


loadTimeline : Int -> Cmd Msg
loadTimeline integrationId =
    Http.get
        { url =
            "/api/timeline?integration_id="
                ++ String.fromInt integrationId
        , expect =
            Http.expectJson (GotTimeline integrationId)
                (Decode.field "events" (Decode.list eventDecoder))
        }


integrationDecoder : Decode.Decoder Integration
integrationDecoder =
    Decode.map2 Integration
        (Decode.field "integration_id" Decode.int)
        (Decode.field "reference_version" Decode.int)


eventDecoder : Decode.Decoder Event
eventDecoder =
    Decode.map6 Event
        (Decode.field "event_id" Decode.string)
        (Decode.field "type" Decode.string)
        (Decode.field "start" (Decode.nullable Decode.string))
        (Decode.field "precision" Decode.string)
        (Decode.field "original_time" (Decode.nullable Decode.string))
        (Decode.field "data" Decode.value)


answerDecoder : Decode.Decoder Answer
answerDecoder =
    Decode.field "payload"
        (Decode.map7 Answer
            (Decode.field "query_id" Decode.string)
            (Decode.field "revision_id" Decode.string)
            (Decode.field "outcome" Decode.string)
            (Decode.field "findings" Decode.value)
            (Decode.field "evidence_ids" (Decode.list Decode.string))
            (Decode.field "assumptions" (Decode.list Decode.string))
            (Decode.field "limitations" (Decode.list Decode.string))
        )


clearAnswer : Model -> Model
clearAnswer model =
    { model
        | answer = Nothing
        , queryProblem = Nothing
        , querying = False
        , generation = model.generation + 1
    }


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        GotIntegrations result ->
            case result of
                Ok integrations ->
                    let
                        cleared =
                            clearAnswer model
                    in
                    case List.head integrations of
                        Just first ->
                            ( { cleared
                                | integrations = integrations
                                , selectedId = Just first.id
                                , events = []
                                , problem = Nothing
                                , loading = True
                              }
                            , loadTimeline first.id
                            )

                        Nothing ->
                            ( { cleared
                                | integrations = []
                                , selectedId = Nothing
                                , events = []
                                , loading = False
                                , problem = Just "No hay integraciones completadas."
                              }
                            , Cmd.none
                            )

                Err problem ->
                    ( { model
                        | loading = False
                        , problem = Just (httpError problem)
                      }
                    , Cmd.none
                    )

        SelectIntegration raw ->
            case String.toInt raw of
                Just integrationId ->
                    let
                        cleared =
                            clearAnswer model
                    in
                    ( { cleared
                        | selectedId = Just integrationId
                        , events = []
                        , loading = True
                        , problem = Nothing
                      }
                    , loadTimeline integrationId
                    )

                Nothing ->
                    ( model, Cmd.none )

        GotTimeline integrationId result ->
            if model.selectedId /= Just integrationId then
                ( model, Cmd.none )

            else
                case result of
                    Ok events ->
                        ( { model
                            | events = events
                            , loading = False
                            , problem = Nothing
                          }
                        , Cmd.none
                        )

                    Err problem ->
                        ( { model
                            | events = []
                            , loading = False
                            , problem = Just (httpError problem)
                          }
                        , Cmd.none
                        )

        ChangeSearch search ->
            ( { model | search = search }, Cmd.none )

        Refresh ->
            let
                cleared =
                    clearAnswer model
            in
            ( { cleared | loading = True, problem = Nothing }
            , loadIntegrations
            )

        ChangeFrom location ->
            let
                cleared =
                    clearAnswer model
            in
            ( { cleared | routeFrom = location }, Cmd.none )

        ChangeTo location ->
            let
                cleared =
                    clearAnswer model
            in
            ( { cleared | routeTo = location }, Cmd.none )

        ChangeSeconds seconds ->
            let
                cleared =
                    clearAnswer model
            in
            ( { cleared | seconds = seconds }, Cmd.none )

        SubmitQuery ->
            if model.querying || model.loading then
                ( model, Cmd.none )

            else
                case ( model.selectedId, String.toInt model.seconds ) of
                    ( Just integrationId, Just seconds ) ->
                        if seconds < 0 || seconds > 86400 then
                            ( { model
                                | queryProblem =
                                    Just "Introduce entre 0 y 86400 segundos."
                              }
                            , Cmd.none
                            )

                        else
                            let
                                token =
                                    model.generation + 1

                                body =
                                    Encode.object
                                        [ ( "integration_id", Encode.int integrationId )
                                        , ( "from", Encode.string model.routeFrom )
                                        , ( "to", Encode.string model.routeTo )
                                        , ( "available_seconds", Encode.int seconds )
                                        ]
                            in
                            ( { model
                                | querying = True
                                , queryProblem = Nothing
                                , answer = Nothing
                                , generation = token
                              }
                            , Http.request
                                { method = "POST"
                                , headers = []
                                , url = "/api/queries"
                                , body = Http.jsonBody body
                                , expect =
                                    Http.expectJson
                                        (GotAnswer token integrationId)
                                        answerDecoder
                                , timeout = Just 12000
                                , tracker = Nothing
                                }
                            )

                    _ ->
                        ( { model
                            | queryProblem =
                                Just "Selecciona una integración y un tiempo entero."
                          }
                        , Cmd.none
                        )

        GotAnswer token integrationId result ->
            if token /= model.generation || model.selectedId /= Just integrationId then
                ( model, Cmd.none )

            else
                case result of
                    Ok answer ->
                        ( { model
                            | querying = False
                            , answer = Just answer
                            , queryProblem = Nothing
                          }
                        , Cmd.none
                        )

                    Err problem ->
                        ( { model
                            | querying = False
                            , queryProblem = Just (httpError problem)
                          }
                        , Cmd.none
                        )


httpError : Http.Error -> String
httpError problem =
    case problem of
        Http.BadUrl _ ->
            "La dirección de la API no es válida."

        Http.Timeout ->
            "La solicitud agotó el tiempo de espera. No repitas automáticamente: podría haberse guardado."

        Http.NetworkError ->
            "No se pudo conectar con la API. La solicitud podría haberse procesado."

        Http.BadStatus status ->
            "La API respondió con error HTTP " ++ String.fromInt status ++ "."

        Http.BadBody _ ->
            "La API devolvió datos con un formato inesperado."


view : Model -> Html Msg
view model =
    let
        query =
            String.toLower (String.trim model.search)

        visible =
            List.filter
                (\event ->
                    String.contains query
                        (String.toLower
                            (event.id
                                ++ " "
                                ++ event.kind
                                ++ " "
                                ++ EventDetails.kindLabel event.kind
                                ++ " "
                                ++ Encode.encode 0 event.details
                            )
                        )
                )
                model.events
    in
    div [ class "page" ]
        [ h1 [] [ text "Halley-7" ]
        , p [] [ text "Investigación de evidencia · Horas UTC" ]
        , div [ class "toolbar" ]
            [ select
                [ onInput SelectIntegration
                , disabled (model.loading || model.querying)
                ]
                (List.map
                    (\integration ->
                        option
                            [ value (String.fromInt integration.id)
                            , selected
                                (model.selectedId == Just integration.id)
                            ]
                            [ text
                                ("Integración "
                                    ++ String.fromInt integration.id
                                    ++ " · Referencias "
                                    ++ String.fromInt integration.referenceVersion
                                )
                            ]
                    )
                    model.integrations
                )
            , button
                [ onClick Refresh
                , disabled (model.loading || model.querying)
                ]
                [ text "Actualizar integraciones" ]
            ]
        , problemView model.problem
        , case model.selectedId of
            Just integrationId ->
                Html.a
                    [ Html.Attributes.href
                        ("/report.html?integration_id="
                            ++ String.fromInt integrationId
                        )
                    , Html.Attributes.target "_blank"
                    , Html.Attributes.rel "noopener"
                    ]
                    [ text "Abrir informe del caso" ]

            Nothing ->
                text ""
        , Html.a
            [ Html.Attributes.href "/investigation.html" ]
            [ text "Abrir consultas y alertas de investigador" ]
        , h2 [] [ text "Cronología" ]
        , input
            [ placeholder "Filtrar por tipo o contenido"
            , value model.search
            , onInput ChangeSearch
            ]
            []
        , if model.loading then
            p [] [ text "Cargando evidencia…" ]

          else
            text ""
        , p []
            [ text
                (String.fromInt (List.length visible)
                    ++ " de "
                    ++ String.fromInt (List.length model.events)
                    ++ " eventos"
                )
            ]
        , p [ class "notice" ]
            [ text "El orden no demuestra precedencia entre intervalos superpuestos. Los eventos sin hora aparecen al final." ]
        , table []
            [ thead []
                [ tr []
                    [ th [] [ text "Hora UTC" ]
                    , th [] [ text "Precisión" ]
                    , th [] [ text "Tipo" ]
                    , th [] [ text "Evidencia interpretada" ]
                    ]
                ]
            , tbody [] (List.map eventRow visible)
            ]
        ]


queryView : Model -> Html Msg
queryView model =
    div []
        [ h2 [] [ text "Consultar recorrido físico" ]
        , p [ class "notice" ]
            [ text "Evalúa conexiones y duración. No demuestra permisos, identidad ni que alguien recorriera la ruta." ]
        , form [ onSubmit SubmitQuery ]
            [ div [ class "toolbar" ]
                [ moduleSelect "Origen" model.routeFrom ChangeFrom model.querying
                , moduleSelect "Destino" model.routeTo ChangeTo model.querying
                , label []
                    [ text "Tiempo disponible en segundos "
                    , input
                        [ type_ "number"
                        , Html.Attributes.min "0"
                        , Html.Attributes.max "86400"
                        , value model.seconds
                        , onInput ChangeSeconds
                        , disabled model.querying
                        ]
                        []
                    ]
                , button
                    [ type_ "submit"
                    , disabled
                        (model.querying
                            || model.loading
                            || model.selectedId == Nothing
                        )
                    ]
                    [ text
                        (if model.querying then
                            "Consultando…"

                         else
                            "Consultar y guardar"
                        )
                    ]
                ]
            ]
        , problemView model.queryProblem
        , case model.answer of
            Just answer ->
                answerView answer

            Nothing ->
                text ""
        ]


moduleSelect : String -> String -> (String -> Msg) -> Bool -> Html Msg
moduleSelect caption current message locked =
    label []
        [ text (caption ++ " ")
        , select [ onInput message, disabled locked ]
            (List.map
                (\location ->
                    option
                        [ value location, selected (location == current) ]
                        [ text location ]
                )
                [ "COM", "DOR", "LAB-A", "LAB-B", "GEN", "RAD", "ALM", "EXT" ]
            )
        ]


answerView : Answer -> Html Msg
answerView answer =
    let
        outcome =
            case answer.outcome of
                "supported" ->
                    "Existe al menos una ruta física en el tiempo indicado."

                "contradicted" ->
                    "No existe una ruta física bajo las condiciones evaluadas."

                _ ->
                    "La información recibida no permite determinarlo."
    in
    div [ class "answer" ]
        [ h3 [] [ text outcome ]
        , p [] [ text ("Consulta guardada: " ++ answer.queryId) ]
        , p [] [ text ("Contexto: " ++ answer.revision) ]
        , pre [] [ text (Encode.encode 2 answer.findings) ]
        , h3 [] [ text "Evidencia utilizada" ]
        , ul [] (List.map (\item -> li [] [ text item ]) answer.evidence)
        , h3 [] [ text "Supuestos" ]
        , ul [] (List.map (\item -> li [] [ text item ]) answer.assumptions)
        , h3 [] [ text "Límites" ]
        , ul [] (List.map (\item -> li [] [ text item ]) answer.limitations)
        ]


problemView : Maybe String -> Html Msg
problemView problem =
    case problem of
        Just message ->
            p [ class "error" ] [ text message ]

        Nothing ->
            text ""


eventRow : Event -> Html Msg
eventRow event =
    tr []
        [ td []
            [ text (Maybe.withDefault "Sin hora determinada" event.start)
            , div [ class "muted" ]
                [ text (Maybe.withDefault "" event.originalTime) ]
            ]
        , td [] [ text (EventDetails.precisionLabel event.precision) ]
        , td [] [ text (EventDetails.kindLabel event.kind) ]
        , td []
            [ EventDetails.view event.details
            , div [ class "muted" ] [ text event.id ]
            ]
        ]
