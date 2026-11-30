port module Investigation exposing (main)

import Browser
import Html exposing (Html, button, div, form, h1, h2, h3, input, label, li, option, p, pre, select, text, ul)
import Html.Attributes exposing (class, disabled, placeholder, selected, type_, value)
import Html.Events exposing (onClick, onInput, onSubmit)
import Http
import Json.Decode as D
import Json.Encode as E
import Time


port storeSession : E.Value -> Cmd msg


type alias Session =
    { id : String
    , name : String
    , token : String
    }


type alias Answer =
    { id : String
    , revision : String
    , outcome : String
    , findings : E.Value
    , evidence : List String
    , assumptions : List String
    , limitations : List String
    }


type alias Alert =
    { id : Int
    , previous : Int
    , current : Int
    , reason : String
    , read : Bool
    }


type alias Model =
    { session : Maybe Session
    , name : String
    , integrations : List Int
    , integration : Int
    , kind : String
    , origin : String
    , destination : String
    , seconds : String
    , sensor : String
    , epoch : String
    , threshold : String
    , answer : Maybe Answer
    , subscribed : Bool
    , alerts : List Alert
    , busy : Bool
    , polling : Bool
    , problem : Maybe String
    , generation : Int
    }


type Msg
    = Change String String
    | Register
    | Logout
    | Refresh
    | Submit
    | Subscribe
    | Poll
    | MarkRead Int
    | GotReply Int Reply


type Reply
    = Registered (Result Http.Error Session)
    | IntegrationsLoaded (Result Http.Error (List Int))
    | Answered (Result Http.Error Answer)
    | Subscribed (Result Http.Error ())
    | AlertsLoaded (Result Http.Error (List Alert))
    | ReadSaved (Result Http.Error ())


main : Program (Maybe Session) Model Msg
main =
    Browser.element
        { init = init
        , update = update
        , view = view
        , subscriptions =
            \model ->
                case model.session of
                    Just _ ->
                        Time.every 3000 (\_ -> Poll)

                    Nothing ->
                        Sub.none
        }


init : Maybe Session -> ( Model, Cmd Msg )
init session =
    let
        model =
            { session = session
            , name = ""
            , integrations = []
            , integration = 0
            , kind = "temperature"
            , origin = "COM"
            , destination = "GEN"
            , seconds = "240"
            , sensor = "T-ALM"
            , epoch = "2254791600"
            , threshold = "-8"
            , answer = Nothing
            , subscribed = False
            , alerts = []
            , busy = False
            , polling = False
            , problem = Nothing
            , generation = 0
            }
    in
    ( model, loadIntegrations model )


send :
    Model
    -> String
    -> String
    -> Http.Body
    -> D.Decoder a
    -> (Result Http.Error a -> Reply)
    -> Cmd Msg
send model method url body decoder reply =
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
        , expect =
            Http.expectJson
                (GotReply model.generation << reply)
                decoder
        , timeout = Just 12000
        , tracker = Nothing
        }


loadIntegrations : Model -> Cmd Msg
loadIntegrations model =
    send model "GET" "/api/integrations" Http.emptyBody
        (D.field "integrations"
            (D.list (D.field "integration_id" D.int))
        )
        IntegrationsLoaded


loadAlerts : Model -> Cmd Msg
loadAlerts model =
    send model "GET" "/api/alerts" Http.emptyBody
        (D.field "alerts" (D.list alertDecoder))
        AlertsLoaded


sessionDecoder : D.Decoder Session
sessionDecoder =
    D.map3 Session
        (D.field "investigator_id" D.string)
        (D.field "name" D.string)
        (D.field "token" D.string)


answerDecoder : D.Decoder Answer
answerDecoder =
    D.field "payload"
        (D.map7 Answer
            (D.field "query_id" D.string)
            (D.field "revision_id" D.string)
            (D.field "outcome" D.string)
            (D.field "findings" D.value)
            (D.field "evidence_ids" (D.list D.string))
            (D.field "assumptions" (D.list D.string))
            (D.field "limitations" (D.list D.string))
        )


alertDecoder : D.Decoder Alert
alertDecoder =
    D.map5 Alert
        (D.field "id" D.int)
        (D.field "previous_integration" D.int)
        (D.field "new_integration" D.int)
        (D.field "reason" D.string)
        (D.field "read" D.bool)


sessionJson : Session -> E.Value
sessionJson session =
    E.object
        [ ( "id", E.string session.id )
        , ( "name", E.string session.name )
        , ( "token", E.string session.token )
        ]


clearAnswer : Model -> Model
clearAnswer model =
    { model
        | answer = Nothing
        , subscribed = False
        , problem = Nothing
        , polling = False
        , generation = model.generation + 1
    }


logout : Model -> ( Model, Cmd Msg )
logout model =
    let
        cleared =
            clearAnswer model
    in
    ( { cleared
        | session = Nothing
        , alerts = []
        , busy = False
      }
    , storeSession E.null
    )


failed : Model -> Http.Error -> ( Model, Cmd Msg )
failed model problem =
    case problem of
        Http.BadStatus 401 ->
            let
                ( cleared, command ) =
                    logout model
            in
            ( { cleared | problem = Just "La sesión venció. Crea otra sesión." }
            , command
            )

        _ ->
            ( { model
                | busy = False
                , polling = False
                , problem = Just (httpError problem)
              }
            , Cmd.none
            )


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        Change fieldName content ->
            let
                changed =
                    case fieldName of
                        "name" ->
                            { model | name = content }

                        "integration" ->
                            { model
                                | integration =
                                    Maybe.withDefault 0 (String.toInt content)
                            }

                        "kind" ->
                            { model | kind = content }

                        "origin" ->
                            { model | origin = content }

                        "destination" ->
                            { model | destination = content }

                        "seconds" ->
                            { model | seconds = content }

                        "sensor" ->
                            { model | sensor = content }

                        "epoch" ->
                            { model | epoch = content }

                        "threshold" ->
                            { model | threshold = content }

                        _ ->
                            model
            in
            ( clearAnswer changed, Cmd.none )

        Register ->
            if model.busy || String.isEmpty (String.trim model.name) then
                ( model, Cmd.none )

            else
                ( { model | busy = True, problem = Nothing }
                , send model "POST" "/api/investigators"
                    (Http.jsonBody
                        (E.object [ ( "name", E.string model.name ) ])
                    )
                    sessionDecoder
                    Registered
                )

        Logout ->
            logout model

        Refresh ->
            let
                cleared =
                    clearAnswer model
            in
            ( { cleared | busy = True }
            , loadIntegrations cleared
            )

        Submit ->
            if model.busy || model.session == Nothing then
                ( model, Cmd.none )

            else
                case queryRequest model of
                    Err problem ->
                        ( { model | problem = Just problem }, Cmd.none )

                    Ok ( url, body ) ->
                        let
                            cleared =
                                clearAnswer model
                        in
                        ( { cleared | busy = True }
                        , send cleared "POST" url
                            (Http.jsonBody body)
                            answerDecoder
                            Answered
                        )

        Subscribe ->
            case model.answer of
                Just answer ->
                    if model.busy || model.subscribed then
                        ( model, Cmd.none )

                    else
                        ( { model | busy = True, problem = Nothing }
                        , send model "POST" "/api/subscriptions"
                            (Http.jsonBody
                                (E.object [ ( "query_id", E.string answer.id ) ])
                            )
                            (D.succeed ())
                            Subscribed
                        )

                Nothing ->
                    ( model, Cmd.none )

        Poll ->
            if model.session == Nothing || model.polling then
                ( model, Cmd.none )

            else
                ( { model | polling = True }, loadAlerts model )

        MarkRead id ->
            ( model
            , send model "POST" "/api/alerts/read"
                (Http.jsonBody (E.object [ ( "alert_id", E.int id ) ]))
                (D.succeed ())
                ReadSaved
            )

        GotReply generation reply ->
            if generation /= model.generation then
                ( model, Cmd.none )

            else
                updateReply reply model


updateReply : Reply -> Model -> ( Model, Cmd Msg )
updateReply reply model =
    case reply of
        Registered result ->
            case result of
                Ok session ->
                    let
                        changed =
                            { model
                                | session = Just session
                                , busy = False
                                , problem = Nothing
                                , alerts = []
                                , generation = model.generation + 1
                            }
                    in
                    ( changed
                    , Cmd.batch
                        [ storeSession (sessionJson session)
                        , loadIntegrations changed
                        ]
                    )

                Err problem ->
                    failed model problem

        IntegrationsLoaded result ->
            case result of
                Ok integrations ->
                    ( { model
                        | integrations = integrations
                        , integration =
                            Maybe.withDefault 0 (List.head integrations)
                        , busy = False
                      }
                    , Cmd.none
                    )

                Err problem ->
                    failed model problem

        Answered result ->
            case result of
                Ok answer ->
                    ( { model
                        | answer = Just answer
                        , busy = False
                        , problem = Nothing
                      }
                    , Cmd.none
                    )

                Err problem ->
                    failed model problem

        Subscribed result ->
            case result of
                Ok _ ->
                    ( { model | subscribed = True, busy = False }, Cmd.none )

                Err problem ->
                    failed model problem

        AlertsLoaded result ->
            case result of
                Ok alerts ->
                    ( { model | alerts = alerts, polling = False }, Cmd.none )

                Err problem ->
                    failed model problem

        ReadSaved result ->
            case result of
                Ok _ ->
                    ( model, loadAlerts model )

                Err problem ->
                    failed model problem


queryRequest : Model -> Result String ( String, E.Value )
queryRequest model =
    if model.integration <= 0 then
        Err "Selecciona una integración."

    else if model.kind == "route" then
        case String.toInt model.seconds of
            Just seconds ->
                if seconds < 0 || seconds > 86400 then
                    Err "El tiempo debe estar entre 0 y 86400 segundos."

                else
                    Ok
                        ( "/api/queries"
                        , E.object
                            [ ( "integration_id", E.int model.integration )
                            , ( "from", E.string model.origin )
                            , ( "to", E.string model.destination )
                            , ( "available_seconds", E.int seconds )
                            ]
                        )

            Nothing ->
                Err "Introduce un tiempo entero."

    else
        case ( String.toInt model.epoch, String.toFloat model.threshold ) of
            ( Just epoch, Just threshold ) ->
                if epoch < 0 || isNaN threshold || isInfinite threshold then
                    Err "Instante o umbral inválidos."

                else
                    Ok
                        ( "/api/temperature-queries"
                        , E.object
                            [ ( "integration_id", E.int model.integration )
                            , ( "sensor", E.string model.sensor )
                            , ( "at_epoch", E.int epoch )
                            , ( "threshold", E.float threshold )
                            ]
                        )

            _ ->
                Err "Introduce un epoch entero y un umbral numérico."


httpError : Http.Error -> String
httpError problem =
    case problem of
        Http.BadStatus status ->
            "La API respondió HTTP " ++ String.fromInt status ++ "."

        Http.Timeout ->
            "Tiempo agotado. La operación podría haberse guardado; no se reintenta automáticamente."

        Http.NetworkError ->
            "No se pudo comunicar con la API."

        Http.BadBody _ ->
            "La respuesta tiene un formato inesperado."

        Http.BadUrl _ ->
            "La dirección no es válida."


view : Model -> Html Msg
view model =
    div [ class "page" ]
        [ h1 [] [ text "Halley-7 · Investigadores" ]
        , case model.problem of
            Just problem ->
                p [ class "error" ] [ text problem ]

            Nothing ->
                text ""
        , case model.session of
            Nothing ->
                form [ onSubmit Register ]
                    [ input
                        [ placeholder "Nombre del investigador"
                        , value model.name
                        , onInput (Change "name")
                        , disabled model.busy
                        ]
                        []
                    , button [ type_ "submit", disabled model.busy ]
                        [ text "Crear sesión local" ]
                    , p []
                        [ text "Cada pestaña conserva su propia sesión. El nombre no verifica una identidad real." ]
                    ]

            Just session ->
                div []
                    [ p [] [ text ("Investigador: " ++ session.name) ]
                    , button [ onClick Logout ] [ text "Cerrar sesión" ]
                    , queryView model
                    , alertsView model
                    ]
        ]


queryView : Model -> Html Msg
queryView model =
    div []
        [ h2 [] [ text "Consultar y seguir evidencia" ]
        , div [ class "toolbar" ]
            [ select
                [ onInput (Change "integration"), disabled model.busy ]
                (List.map
                    (\id ->
                        option
                            [ value (String.fromInt id)
                            , selected (id == model.integration)
                            ]
                            [ text ("Integración " ++ String.fromInt id) ]
                    )
                    model.integrations
                )
            , button [ onClick Refresh, disabled model.busy ]
                [ text "Actualizar publicaciones" ]
            ]
        , form [ onSubmit Submit ]
            [ select [ onInput (Change "kind"), disabled model.busy ]
                [ option
                    [ value "temperature", selected (model.kind == "temperature") ]
                    [ text "Última temperatura bajo un umbral" ]
                , option
                    [ value "route", selected (model.kind == "route") ]
                    [ text "Recorrido físico" ]
                ]
            , if model.kind == "route" then
                div [ class "toolbar" ]
                    [ chooser model "Origen" "origin" model.origin modules
                    , chooser model "Destino" "destination" model.destination modules
                    , field model "Segundos disponibles" "seconds" model.seconds
                    ]

              else
                div [ class "toolbar" ]
                    [ chooser model "Sensor" "sensor" model.sensor [ "T-ALM", "T-EXT" ]
                    , field model "Hasta epoch UTC" "epoch" model.epoch
                    , field model "Umbral °C" "threshold" model.threshold
                    , p [] [ text "2254791600 corresponde a 2041-06-14 03:00 UTC. Se compara la última lectura disponible, no una temperatura constante." ]
                    ]
            , button
                [ type_ "submit"
                , disabled (model.busy || model.integration <= 0)
                ]
                [ text
                    (if model.busy then
                        "Procesando…"

                     else
                        "Consultar y guardar"
                    )
                ]
            ]
        , case model.answer of
            Nothing ->
                text ""

            Just answer ->
                div []
                    [ h3 [] [ text (outcomeText answer.outcome) ]
                    , p [] [ text ("Consulta: " ++ answer.id) ]
                    , p [] [ text ("Contexto: " ++ answer.revision) ]
                    , pre [] [ text (E.encode 2 answer.findings) ]
                    , h3 [] [ text "Evidencia" ]
                    , stringList answer.evidence
                    , h3 [] [ text "Supuestos" ]
                    , stringList answer.assumptions
                    , h3 [] [ text "Límites" ]
                    , stringList answer.limitations
                    , button
                        [ onClick Subscribe
                        , disabled (model.busy || model.subscribed)
                        ]
                        [ text
                            (if model.subscribed then
                                "Suscripción activa"

                             else
                                "Avisarme si cambia esta respuesta"
                            )
                        ]
                    ]
        ]


alertsView : Model -> Html Msg
alertsView model =
    div []
        [ h2 [] [ text "Mis alertas" ]
        , p [] [ text "Se consultan cada tres segundos. El evaluador Java debe estar funcionando." ]
        , if List.isEmpty model.alerts then
            p [] [ text "No hay alertas." ]

          else
            div []
                (List.map
                    (\alert ->
                        div [ class "entry" ]
                            [ h3 [] [ text ("Alerta " ++ String.fromInt alert.id) ]
                            , p [] [ text alert.reason ]
                            , p []
                                [ text
                                    ("Integración "
                                        ++ String.fromInt alert.previous
                                        ++ " → "
                                        ++ String.fromInt alert.current
                                    )
                                ]
                            , button
                                [ onClick (MarkRead alert.id)
                                , disabled alert.read
                                ]
                                [ text
                                    (if alert.read then
                                        "Leída"

                                     else
                                        "Marcar como leída"
                                    )
                                ]
                            ]
                    )
                    model.alerts
                )
        ]


field : Model -> String -> String -> String -> Html Msg
field model caption key current =
    label []
        [ text (caption ++ " ")
        , input
            [ value current
            , onInput (Change key)
            , disabled model.busy
            ]
            []
        ]


chooser : Model -> String -> String -> String -> List String -> Html Msg
chooser model caption key current choices =
    label []
        [ text (caption ++ " ")
        , select [ onInput (Change key), disabled model.busy ]
            (List.map
                (\choice ->
                    option
                        [ value choice, selected (choice == current) ]
                        [ text choice ]
                )
                choices
            )
        ]


modules : List String
modules =
    [ "COM", "DOR", "LAB-A", "LAB-B", "GEN", "RAD", "ALM", "EXT" ]


stringList : List String -> Html Msg
stringList values =
    ul [] (List.map (\item -> li [] [ text item ]) values)


outcomeText : String -> String
outcomeText outcome =
    case outcome of
        "supported" ->
            "La evidencia sostiene la proposición consultada."

        "contradicted" ->
            "La evidencia contradice la proposición consultada."

        _ ->
            "La evidencia no permite decidir."