module Main exposing (main)

import Browser
import Html exposing (Html, button, div, h1, h2, input, option, p, select, table, tbody, td, text, th, thead, tr)
import Html.Attributes exposing (class, disabled, placeholder, selected, value)
import Html.Events exposing (onClick, onInput)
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


type alias Model =
    { integrations : List Integration
    , selectedId : Maybe Int
    , events : List Event
    , loading : Bool
    , problem : Maybe String
    , search : String
    }


type Msg
    = GotIntegrations (Result Http.Error (List Integration))
    | SelectIntegration String
    | GotTimeline Int (Result Http.Error (List Event))
    | ChangeSearch String
    | Refresh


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


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        GotIntegrations result ->
            case result of
                Ok integrations ->
                    case List.head integrations of
                        Just first ->
                            ( { model
                                | integrations = integrations
                                , selectedId = Just first.id
                                , events = []
                                , problem = Nothing
                                , loading = True
                              }
                            , loadTimeline first.id
                            )

                        Nothing ->
                            ( { model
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
                    ( { model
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
            ( { model | loading = True, problem = Nothing }
            , loadIntegrations
            )


httpError : Http.Error -> String
httpError problem =
    case problem of
        Http.BadUrl _ ->
            "La dirección de la API no es válida."

        Http.Timeout ->
            "La API tardó demasiado en responder."

        Http.NetworkError ->
            "No se pudo conectar con la API."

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
                                ++ Encode.encode 0 event.details
                            )
                        )
                )
                model.events
    in
    div [ class "page" ]
        [ h1 [] [ text "Halley-7" ]
        , p [] [ text "Cronología de evidencia · Horas UTC" ]
        , div [ class "toolbar" ]
            [ select
                [ onInput SelectIntegration
                , disabled model.loading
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
                [ onClick Refresh, disabled model.loading ]
                [ text "Actualizar integraciones" ]
            , input
                [ placeholder "Filtrar por tipo o contenido"
                , value model.search
                , onInput ChangeSearch
                ]
                []
            ]
        , case model.problem of
            Just problem ->
                p [ class "error" ] [ text problem ]

            Nothing ->
                text ""
        , if model.loading then
            p [] [ text "Cargando evidencia…" ]

          else
            text ""
        , h2 []
            [ text
                (String.fromInt (List.length visible)
                    ++ " de "
                    ++ String.fromInt (List.length model.events)
                    ++ " eventos"
                )
            ]
        , p [ class "notice" ]
            [ text "El orden de presentación no demuestra precedencia entre intervalos superpuestos. Los eventos sin hora aparecen al final." ]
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


eventRow : Event -> Html Msg
eventRow event =
    tr []
        [ td []
            [ text
                (Maybe.withDefault "Sin hora determinada" event.start)
            , div [ class "muted" ]
                [ text (Maybe.withDefault "" event.originalTime) ]
            ]
        , td [] [ text event.precision ]
        , td [] [ text event.kind ]
        , td []
            [ div [] [ text (Encode.encode 0 event.details) ]
            , div [ class "muted" ] [ text event.id ]
            ]
        ]