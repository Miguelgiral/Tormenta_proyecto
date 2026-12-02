module Report exposing (main)

import Browser
import EventDetails
import Html exposing (Html, article, div, h1, h2, h3, li, p, pre, section, text, ul)
import Html.Attributes exposing (class)
import Http
import Json.Decode as Decode
import Json.Encode as Encode


type alias Report =
    { integration : Int
    , referenceVersion : Int
    , generatedAt : String
    , view : String
    , sources : List Source
    , events : List Event
    , issues : List Issue
    , queries : List Query
    }


type alias Source =
    { name : String
    , hash : String
    , valid : Bool
    }


type alias Event =
    { id : Int
    , key : String
    , start : Maybe String
    , precision : String
    , details : Encode.Value
    , origins : Encode.Value
    }


type alias Issue =
    { id : Int
    , category : String
    , description : String
    , treatment : String
    , records : List Int
    , events : List Int
    }


type alias Query =
    { id : String
    , integration : Int
    , view : String
    , request : Encode.Value
    , response : Encode.Value
    }


type Model
    = Loading
    | Failed String
    | Ready Report


type Msg
    = GotReport (Result Http.Error Report)


main : Program Int Model Msg
main =
    Browser.element
        { init =
            \integrationId ->
                ( Loading
                , Http.get
                    { url =
                        "/api/report?integration_id="
                            ++ String.fromInt integrationId
                    , expect = Http.expectJson GotReport reportDecoder
                    }
                )
        , update = update
        , view = view
        , subscriptions = \_ -> Sub.none
        }


update : Msg -> Model -> ( Model, Cmd Msg )
update msg _ =
    case msg of
        GotReport result ->
            case result of
                Ok report ->
                    ( Ready report, Cmd.none )

                Err problem ->
                    ( Failed (errorMessage problem), Cmd.none )


errorMessage : Http.Error -> String
errorMessage problem =
    case problem of
        Http.BadStatus status ->
            "No se pudo obtener el informe. HTTP "
                ++ String.fromInt status

        Http.BadBody _ ->
            "Los datos recibidos no tienen el formato esperado."

        Http.Timeout ->
            "La solicitud agotó el tiempo de espera."

        Http.NetworkError ->
            "No se pudo conectar con la API."

        Http.BadUrl _ ->
            "La dirección del informe no es válida."


reportDecoder : Decode.Decoder Report
reportDecoder =
    Decode.map8 Report
        (Decode.field "integration_id" Decode.int)
        (Decode.field "reference_version" Decode.int)
        (Decode.field "generated_at" Decode.string)
        (Decode.field "view" Decode.string)
        (Decode.field "sources" (Decode.list sourceDecoder))
        (Decode.field "events" (Decode.list eventDecoder))
        (Decode.field "issues" (Decode.list issueDecoder))
        (Decode.field "queries" (Decode.list queryDecoder))


sourceDecoder : Decode.Decoder Source
sourceDecoder =
    Decode.map3 Source
        (Decode.field "name" Decode.string)
        (Decode.field "sha256" Decode.string)
        (Decode.field "hash_valid" Decode.bool)


eventDecoder : Decode.Decoder Event
eventDecoder =
    Decode.map6 Event
        (Decode.field "id" Decode.int)
        (Decode.field "event_id" Decode.string)
        (Decode.field "start" (Decode.nullable Decode.string))
        (Decode.field "precision" Decode.string)
        (Decode.field "data" Decode.value)
        (Decode.field "origins" Decode.value)


issueDecoder : Decode.Decoder Issue
issueDecoder =
    Decode.map6 Issue
        (Decode.field "id" Decode.int)
        (Decode.field "category" Decode.string)
        (Decode.field "description" Decode.string)
        (Decode.field "treatment" Decode.string)
        (Decode.field "record_ids" (Decode.list Decode.int))
        (Decode.field "event_ids" (Decode.list Decode.int))


queryDecoder : Decode.Decoder Query
queryDecoder =
    Decode.map5 Query
        (Decode.field "id" Decode.string)
        (Decode.field "integration_id" Decode.int)
        (Decode.field "view" Decode.string)
        (Decode.field "request" Decode.value)
        (Decode.field "response" Decode.value)


view : Model -> Html Msg
view model =
    case model of
        Loading ->
            p [] [ text "Preparando informe del caso…" ]

        Failed problem ->
            p [ class "error" ] [ text problem ]

        Ready report ->
            article []
                [ h1 [] [ text "Halley-7 · Informe del caso" ]
                , p []
                    [ text
                        ("Integración "
                            ++ String.fromInt report.integration
                            ++ " · Referencias "
                            ++ String.fromInt report.referenceVersion
                        )
                    ]
                , p [] [ text ("Datos obtenidos: " ++ report.generatedAt) ]
                , p [] [ text ((if report.view == "corrected" then "Vista corregida" else "Vista original") ++ " · Tiempos UTC") ]
                , section []
                    [ h2 [] [ text "1. Alcance y resumen" ]
                    , p []
                        [ text
                            (String.fromInt (List.length report.sources)
                                ++ " fuentes; "
                                ++ String.fromInt (List.length report.events)
                                ++ " eventos; "
                                ++ String.fromInt (List.length report.issues)
                                ++ " anomalías; "
                                ++ String.fromInt (List.length report.queries)
                                ++ " consultas respondidas."
                            )
                        ]
                    , p []
                        [ text "El informe reúne la evidencia interpretada y las respuestas almacenadas. No determina por sí solo el destino de Irene ni identifica al portador de una tarjeta." ]
                    , p []
                        [ text "El orden cronológico utiliza el inicio de cada intervalo. No demuestra precedencia entre intervalos superpuestos. Los eventos sin hora determinada se presentan al final." ]
                    ]
                , section []
                    [ h2 [] [ text "2. Fuentes y comprobación de hashes" ]
                    , p []
                        [ text "La coincidencia del hash comprueba el contenido almacenado respecto de su hash registrado; no prueba por sí sola autenticidad ni protege frente a un administrador." ]
                    , ul [] (List.map sourceView report.sources)
                    ]
                , section []
                    (h2 [] [ text "3. Cronología reconstruida" ]
                        :: List.map eventView report.events
                    )
                , section []
                    (h2 [] [ text "4. Problemas de las fuentes" ]
                        :: List.map issueView report.issues
                    )
                , section []
                    (h2 [] [ text "5. Preguntas y respuestas almacenadas" ]
                        :: (if List.isEmpty report.queries then
                                [ p [] [ text "No hay consultas respondidas para esta integración." ] ]

                            else
                                List.map queryView report.queries
                           )
                    )
                , section []
                    [ h2 [] [ text "6. Límites del sistema actual" ]
                    , p []
                        [ text "El investigador puede consultar recorridos, temperaturas, ocupación, tarjetas, puertas y testimonios. Una ruta posible expresa viabilidad física. La identidad del portador requiere evidencia adicional." ]
                    , p []
                        [ text "Las consultas conservan su revisión y su instantánea original. La vista del informe identifica si la integración incorpora correcciones." ]
                    ]
                ]


sourceView : Source -> Html Msg
sourceView source =
    li []
        [ h3 [] [ text source.name ]
        , p [ class "identifier" ] [ text ("SHA-256: " ++ source.hash) ]
        , p []
            [ text
                (if source.valid then
                    "Hash coincidente."

                 else
                    "ATENCIÓN: el hash no coincide con el contenido."
                )
            ]
        ]


eventView : Event -> Html Msg
eventView event =
    let
        kind =
            Decode.decodeValue (Decode.field "type" Decode.string) event.details
                |> Result.map EventDetails.kindLabel
                |> Result.withDefault "Evento"
    in
    div [ class "entry" ]
        [ h3 []
            [ text kind ]
        , p []
            [ text
                (Maybe.withDefault "Sin hora determinada" event.start
                    ++ " · "
                    ++ EventDetails.precisionLabel event.precision
                )
            ]
        , p [ class "identifier" ]
            [ text
                ("Evento "
                    ++ String.fromInt event.id
                    ++ " · "
                    ++ event.key
                )
            ]
        , EventDetails.view event.details
        , p [] [ text "Registros originales de soporte:" ]
        , pre [] [ text (Encode.encode 2 event.origins) ]
        ]


issueView : Issue -> Html Msg
issueView issue =
    div [ class "entry" ]
        [ h3 []
            [ text
                ("Anomalía "
                    ++ String.fromInt issue.id
                    ++ " · "
                    ++ issue.category
                )
            ]
        , p [] [ text issue.description ]
        , p [] [ text ("Tratamiento: " ++ issue.treatment) ]
        , p []
            [ text
                ("Registros: "
                    ++ idList issue.records
                    ++ " · Eventos: "
                    ++ idList issue.events
                )
            ]
        ]


queryView : Query -> Html Msg
queryView query =
    div [ class "entry" ]
        [ h3 [] [ text ("Consulta " ++ query.id) ]
        , p []
            [ text
                ("Integración "
                    ++ String.fromInt query.integration
                    ++ " · Vista "
                    ++ query.view
                )
            ]
        , p [] [ text "Pregunta:" ]
        , pre []
            [ text
                (case Decode.decodeValue
                    (Decode.at [ "payload", "question" ] Decode.value)
                    query.request of
                    Ok question ->
                        Encode.encode 2 question

                    Err _ ->
                        Encode.encode 2 query.request
                )
            ]
        , p [] [ text "Respuesta, evidencias, supuestos y límites:" ]
        , pre [] [ text (Encode.encode 2 query.response) ]
        ]


idList : List Int -> String
idList identifiers =
    if List.isEmpty identifiers then
        "Sin vínculos de este tipo"

    else
        String.join ", " (List.map String.fromInt identifiers)
