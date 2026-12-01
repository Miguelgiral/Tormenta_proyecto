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
    , warnings : List String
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
    , place : String
    , card : String
    , door : String
    , fromTime : String
    , toTime : String
    , atTime : String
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
            , place = "ALM"
            , card = "LP-04"
            , door = "P8"
            , fromTime = "2041-06-14 01:30"
            , toTime = "2041-06-14 02:30"
            , atTime = "2041-06-14 01:39:47"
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
        (D.map8 Answer
            (D.field "query_id" D.string)
            (D.field "revision_id" D.string)
            (D.field "outcome" D.string)
            (D.field "findings" D.value)
            (D.field "evidence_ids" (D.list D.string))
            (D.field "assumptions" (D.list D.string))
            (D.field "limitations" (D.list D.string))
            (D.oneOf
                [ D.field "warnings" (D.list (D.field "type" D.string))
                , D.succeed []
                ]
            )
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

                        "place" ->
                            { model | place = content }

                        "card" ->
                            { model | card = content }

                        "door" ->
                            { model | door = content }

                        "fromTime" ->
                            { model | fromTime = content }

                        "toTime" ->
                            { model | toTime = content }

                        "atTime" ->
                            { model | atTime = content }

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

    else if List.member model.kind forensicKinds then
        forensicParameters model
            |> Result.map
                (\parameters ->
                    ( "/api/forensic-queries"
                    , E.object
                        [ ( "integration_id", E.int model.integration )
                        , ( "type", E.string model.kind )
                        , ( "parameters", E.object parameters )
                        ]
                    )
                )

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
            [ [ option
                    [ value "temperature", selected (model.kind == "temperature") ]
                    [ text "Última temperatura bajo un umbral" ]
                , option
                    [ value "route", selected (model.kind == "route") ]
                    [ text "Recorrido físico" ]
                ]
                    |> (\base -> base ++ List.map (kindOption model) forensicKinds)
                    |> select [ onInput (Change "kind"), disabled model.busy ]
            , if List.member model.kind forensicKinds then
                forensicInputs model

              else if model.kind == "route" then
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
                    , if List.member model.kind forensicKinds then
                        div []
                            [ h3 [] [ text "Resumen" ]
                            , stringList (forensicSummary model.kind answer.findings)
                            ]

                      else
                        text ""
                    , if List.isEmpty answer.warnings then
                        text ""

                      else
                        div []
                            [ h3 [] [ text "Avisos del razonamiento" ]
                            , stringList answer.warnings
                            ]
                    , h3 [] [ text "Detalle completo" ]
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





forensicKinds : List String
forensicKinds =
    [ "who_in_module", "where_person", "who_used_card", "door_opened", "testimony_check" ]


kindLabel : String -> String
kindLabel kind =
    case kind of
        "who_in_module" ->
            "¿Quién pudo estar en un módulo?"

        "where_person" ->
            "¿Dónde pudo estar una persona?"

        "who_used_card" ->
            "¿Quién pudo usar una tarjeta?"

        "door_opened" ->
            "¿Se abrió una puerta?"

        "testimony_check" ->
            "Contrastar testimonios"

        other ->
            other


kindOption : Model -> String -> Html Msg
kindOption model kind =
    option [ value kind, selected (model.kind == kind) ] [ text (kindLabel kind) ]


cards : List String
cards =
    [ "JS-01", "DV-02", "MR-03", "LP-04", "AK-05", "IV-07" ]


doors : List String
doors =
    [ "P1", "P2", "P3", "P4", "P5", "P6", "P7", "P8" ]


forensicInputs : Model -> Html Msg
forensicInputs model =
    let
        interval =
            [ field model "Desde (UTC)" "fromTime" model.fromTime
            , field model "Hasta (UTC)" "toTime" model.toTime
            ]

        hint =
            p [] [ text "Formato AAAA-MM-DD HH:MM o HH:MM:SS, en UTC. Ejemplo: 2041-06-14 01:39:47." ]
    in
    div [ class "toolbar" ]
        ((case model.kind of
            "who_in_module" ->
                chooser model "Módulo" "place" model.place modules :: interval

            "where_person" ->
                [ chooser model "Tarjeta de la persona" "card" model.card cards
                , field model "Instante (UTC)" "atTime" model.atTime
                ]

            "who_used_card" ->
                chooser model "Tarjeta" "card" model.card cards :: interval

            "door_opened" ->
                chooser model "Puerta" "door" model.door doors :: interval

            _ ->
                interval
         )
            ++ [ hint ]
        )


forensicParameters : Model -> Result String (List ( String, E.Value ))
forensicParameters model =
    let
        interval =
            Result.map2
                (\from to ->
                    if from > to then
                        Err "El inicio debe ser anterior al final."

                    else if to - from > 259200 then
                        Err "El intervalo puede durar como máximo tres días."

                    else
                        Ok [ ( "from_epoch", E.int from ), ( "to_epoch", E.int to ) ]
                )
                (parseUtc model.fromTime)
                (parseUtc model.toTime)
                |> Result.andThen identity
    in
    case model.kind of
        "who_in_module" ->
            Result.map ((::) ( "module", E.string model.place )) interval

        "where_person" ->
            parseUtc model.atTime
                |> Result.map
                    (\at -> [ ( "card", E.string model.card ), ( "at_epoch", E.int at ) ])

        "who_used_card" ->
            Result.map ((::) ( "card", E.string model.card )) interval

        "door_opened" ->
            Result.map ((::) ( "door", E.string model.door )) interval

        _ ->
            interval



-- FECHAS UTC
-- Conversión pura entre "AAAA-MM-DD HH:MM[:SS]" y segundos POSIX.


parseUtc : String -> Result String Int
parseUtc raw =
    case String.words (String.trim raw) of
        [ datePart, timePart ] ->
            case ( List.map String.toInt (String.split "-" datePart), List.map String.toInt (String.split ":" timePart) ) of
                ( [ Just y, Just mo, Just d ], [ Just h, Just mi ] ) ->
                    toEpoch y mo d h mi 0

                ( [ Just y, Just mo, Just d ], [ Just h, Just mi, Just s ] ) ->
                    toEpoch y mo d h mi s

                _ ->
                    Err ("Fecha inválida: " ++ raw)

        _ ->
            Err ("Usa el formato AAAA-MM-DD HH:MM: " ++ raw)


toEpoch : Int -> Int -> Int -> Int -> Int -> Int -> Result String Int
toEpoch y mo d h mi s =
    if mo < 1 || mo > 12 || d < 1 || d > 31 || h > 23 || mi > 59 || s > 59 || h < 0 || mi < 0 || s < 0 then
        Err "Fecha u hora fuera de rango."

    else
        Ok (daysFromCivil y mo d * 86400 + h * 3600 + mi * 60 + s)


{-| Días desde 1970-01-01 (algoritmo de Howard Hinnant). -}
daysFromCivil : Int -> Int -> Int -> Int
daysFromCivil year month day =
    let
        y =
            if month <= 2 then
                year - 1

            else
                year

        era =
            y // 400

        yoe =
            y - era * 400

        mp =
            modBy 12 (month + 9)

        doy =
            (153 * mp + 2) // 5 + day - 1

        doe =
            yoe * 365 + yoe // 4 - yoe // 100 + doy
    in
    era * 146097 + doe - 719468


formatEpoch : Int -> String
formatEpoch epoch =
    let
        days =
            epoch // 86400

        secs =
            epoch - days * 86400

        z =
            days + 719468

        era =
            z // 146097

        doe =
            z - era * 146097

        yoe =
            (doe - doe // 1460 + doe // 36524 - doe // 146096) // 365

        doy =
            doe - (365 * yoe + yoe // 4 - yoe // 100)

        mp =
            (5 * doy + 2) // 153

        d =
            doy - (153 * mp + 2) // 5 + 1

        m =
            if mp < 10 then
                mp + 3

            else
                mp - 9

        y =
            yoe
                + era
                * 400
                + (if m <= 2 then
                    1

                   else
                    0
                  )

        two n =
            String.padLeft 2 '0' (String.fromInt n)
    in
    String.fromInt y
        ++ "-"
        ++ two m
        ++ "-"
        ++ two d
        ++ " "
        ++ two (secs // 3600)
        ++ ":"
        ++ two (modBy 60 (secs // 60))
        ++ ":"
        ++ two (modBy 60 secs)



-- RESUMEN DE RESPUESTAS FORENSES
-- Cada tipo tiene su decodificador; si el formato cambia,
-- se muestra un aviso y queda el detalle completo.


forensicSummary : String -> E.Value -> List String
forensicSummary kind findings =
    let
        decoder =
            case kind of
                "where_person" ->
                    firstFinding wherePersonLines

                "who_in_module" ->
                    firstFinding whoInModuleLines

                "who_used_card" ->
                    firstFinding whoUsedCardLines

                "door_opened" ->
                    firstFinding doorOpenedLines

                _ ->
                    D.map List.concat (D.list testimonyLines)
    in
    case D.decodeValue decoder findings of
        Ok lines ->
            if List.isEmpty lines then
                [ "Sin elementos que resumir." ]

            else
                lines

        Err _ ->
            [ "No se pudo resumir la respuesta; revisa el detalle completo." ]


firstFinding : D.Decoder (List String) -> D.Decoder (List String)
firstFinding decoder =
    D.index 0 decoder


statusText : String -> String
statusText status =
    case status of
        "possible" ->
            "posible"

        "excluded" ->
            "descartado"

        "compatible" ->
            "compatible"

        "contradicted" ->
            "contradicho por instrumentos"

        "contradicted_under_hypothesis" ->
            "contradicho bajo la hipótesis H"

        "time_discrepancy" ->
            "discrepancia temporal"

        "undetermined" ->
            "indeterminado"

        "reported_lost" ->
            "reportada perdida"

        "assumed_with_holder" ->
            "se supone en manos de su titular (H)"

        "in_question" ->
            "puesta en duda"

        other ->
            other


reasonText : String -> String
reasonText reason =
    case reason of
        "presence_sensor_counted_zero" ->
            "el sensor contó 0 personas (evidencia dura)"

        "unreachable_from_anchors" ->
            "inalcanzable desde sus registros (bajo H)"

        other ->
            other


excludedReason : D.Decoder String
excludedReason =
    D.oneOf
        [ D.at [ "detail", "reason" ] D.string |> D.map reasonText
        , D.field "reasons" (D.list (D.field "reason" D.string))
            |> D.map (List.map reasonText >> unique >> String.join "; ")
        , D.succeed ""
        ]


wherePersonLines : D.Decoder (List String)
wherePersonLines =
    D.map5
        (\name possible cardStatus moduleLines records ->
            [ name ++ ": módulos posibles → " ++ String.join ", " possible
            , "Tarjeta: " ++ statusText cardStatus
            ]
                ++ moduleLines
                ++ records
        )
        (D.field "name" D.string)
        (D.field "possible_modules" (D.list D.string))
        (D.at [ "card_status", "status" ] D.string)
        (D.field "modules"
            (D.list
                (D.map3
                    (\m st why ->
                        m
                            ++ ": "
                            ++ statusText st
                            ++ (if st == "excluded" then
                                    " — " ++ why

                                else
                                    ""
                               )
                    )
                    (D.field "module" D.string)
                    (D.field "status" D.string)
                    excludedReason
                )
            )
        )
        (D.oneOf
            [ D.field "nearby_card_records" (D.list recordLine)
            , D.succeed []
            ]
        )


recordLine : D.Decoder String
recordLine =
    D.map5
        (\door at result crossing card ->
            "Registro "
                ++ card
                ++ door
                ++ " "
                ++ formatEpoch at
                ++ " "
                ++ result
                ++ (if crossing == "no_crossing_access_denied" then
                        " — intento sin cruce"

                    else
                        ""
                   )
        )
        (D.field "door" D.string)
        (D.field "at_epoch" D.int)
        (D.field "result" D.string)
        (D.oneOf [ D.field "crossing" D.string, D.succeed "" ])
        (D.oneOf [ D.field "card" D.string |> D.map (\c -> c ++ " en "), D.succeed "" ])


whoInModuleLines : D.Decoder (List String)
whoInModuleLines =
    D.map3
        (\readings crossings people -> readings ++ crossings ++ people)
        (D.field "presence_readings"
            (D.list
                (D.map2 (\at n -> "Sensor " ++ formatEpoch at ++ ": " ++ String.fromInt n ++ " persona(s)")
                    (D.field "at_epoch" D.int)
                    (D.field "people" D.int)
                )
            )
        )
        (D.field "card_crossings" (D.list recordLineSimple))
        (D.field "people"
            (D.list
                (D.map3
                    (\name st why ->
                        name
                            ++ ": "
                            ++ statusText st
                            ++ (if st == "excluded" then
                                    " — " ++ why

                                else
                                    ""
                               )
                    )
                    (D.field "name" D.string)
                    (D.field "status" D.string)
                    excludedReason
                )
            )
        )


recordLineSimple : D.Decoder String
recordLineSimple =
    D.map4 (\card door from to -> "Cruce registrado: " ++ card ++ " por " ++ door ++ " (" ++ from ++ " → " ++ to ++ ")")
        (D.field "card" D.string)
        (D.field "door" D.string)
        (D.field "from" D.string)
        (D.field "to" D.string)


whoUsedCardLines : D.Decoder (List String)
whoUsedCardLines =
    D.map3
        (\holder cardStatus uses ->
            ("Titular: " ++ holder ++ " · tarjeta " ++ statusText cardStatus) :: uses
        )
        (D.oneOf [ D.at [ "holder", "name" ] D.string, D.succeed "desconocido" ])
        (D.at [ "card_status", "status" ] D.string)
        (D.field "uses"
            (D.list
                (D.map5
                    (\door at result candidates permission ->
                        formatEpoch at
                            ++ " "
                            ++ door
                            ++ " "
                            ++ result
                            ++ " ("
                            ++ permission
                            ++ ") → candidatos: "
                            ++ (if List.isEmpty candidates then
                                    "ninguno"

                                else
                                    String.join ", " candidates
                               )
                    )
                    (D.field "door" D.string)
                    (D.field "at_epoch" D.int)
                    (D.field "result" D.string)
                    (D.field "candidates" (D.list D.string))
                    (D.field "card_permission" D.string)
                )
            )
        )


doorOpenedLines : D.Decoder (List String)
doorOpenedLines =
    D.map5
        (\basis mode records thermal inside ->
            [ "Base de la conclusión: " ++ basis
            , "Cruce sin registro posible por: " ++ mode
            , "Registros de tarjeta en el intervalo: " ++ String.fromInt (List.length records)
            ]
                ++ thermal
                ++ [ "Pudieron estar dentro: "
                        ++ (if List.isEmpty inside then
                                "nadie"

                            else
                                String.join ", " inside
                           )
                   ]
        )
        (D.field "basis" D.string)
        (D.field "unrecorded_crossing_mode" D.string)
        (D.field "card_records" (D.list D.value))
        (D.field "thermal_evidence"
            (D.list
                (D.map3
                    (\from to drop ->
                        "Caída térmica de "
                            ++ String.fromFloat drop
                            ++ " °C entre "
                            ++ formatEpoch from
                            ++ " y "
                            ++ formatEpoch to
                    )
                    (D.field "from_epoch" D.int)
                    (D.field "to_epoch" D.int)
                    (D.field "drop" D.float)
                )
            )
        )
        (D.field "people_who_could_be_inside" (D.list (D.field "name" D.string)))


testimonyLines : D.Decoder (List String)
testimonyLines =
    D.map5
        (\speaker claim status rule at ->
            [ at
                ++ " · "
                ++ speaker
                ++ " · "
                ++ claim
                ++ " → "
                ++ statusText status
                ++ " (regla "
                ++ rule
                ++ ")"
            ]
        )
        (D.field "speaker"
            (D.oneOf
                [ D.map2 (\card match -> card ++ " [" ++ match ++ "]")
                    (D.field "card" D.string)
                    (D.field "match" D.string)
                , D.map (\l -> l ++ " [sin identificar]") (D.field "label" D.string)
                ]
            )
        )
        (D.field "claim"
            (D.map3
                (\t subject m ->
                    t
                        ++ Maybe.withDefault "" (Maybe.map (\who -> " de " ++ who) subject)
                        ++ Maybe.withDefault "" (Maybe.map (\mod -> " en " ++ mod) m)
                )
                (D.field "type" D.string)
                (D.maybe
                    (D.field "subject"
                        (D.map2 (\card match -> card ++ " [" ++ match ++ "]")
                            (D.field "card" D.string)
                            (D.field "match" D.string)
                        )
                    )
                )
                (D.maybe (D.field "module" D.string))
            )
        )
        (D.field "status" D.string)
        (D.field "rule" D.string)
        (D.field "from_epoch" (D.nullable D.int)
            |> D.map (Maybe.map formatEpoch >> Maybe.withDefault "hora desconocida")
        )


unique : List String -> List String
unique values =
    List.foldl
        (\item acc ->
            if List.member item acc then
                acc

            else
                acc ++ [ item ]
        )
        []
        values