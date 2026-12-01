module EventDetails exposing (kindLabel, precisionLabel, view)

import Html exposing (Html, div, p, strong, text)
import Html.Attributes exposing (class)
import Json.Decode as Decode
import Json.Encode as Encode


kindLabel : String -> String
kindLabel kind =
    case kind of
        "logbook_entry" ->
            "Entrada de bitácora"

        "radio_message" ->
            "Mensaje de radio"

        "card_access" ->
            "Registro de tarjeta"

        "energy_reading" ->
            "Consumo eléctrico"

        "power_cut" ->
            "Corte de energía"

        "power_restored" ->
            "Energía restablecida"

        "presence_reading" ->
            "Lectura de presencia"

        "presence_unavailable" ->
            "Sensor de presencia sin datos"

        "temperature_reading" ->
            "Lectura de temperatura"

        _ ->
            String.replace "_" " " kind


precisionLabel : String -> String
precisionLabel precision =
    case precision of
        "exact" ->
            "Exacta"

        "minute" ->
            "Al minuto"

        "day" ->
            "Al día"

        "approximate" ->
            "Aproximada"

        "unknown" ->
            "Indeterminada"

        _ ->
            precision


view : Encode.Value -> Html msg
view details =
    let
        fields =
            Decode.decodeValue (Decode.keyValuePairs Decode.value) details
                |> Result.withDefault []

        field name =
            Decode.decodeValue (Decode.field name Decode.string) details
                |> Result.withDefault ""

        kind =
            field "type"

        order =
            [ "speaker", "card", "door", "from", "to", "result", "module", "people"
            , "sensor", "celsius", "affected", "readings", "message", "note"
            ]

        ordered =
            List.filterMap
                (\name -> List.head (List.filter (\( key, _ ) -> key == name) fields))
                order
                ++ List.filter (\( key, _ ) -> key /= "type" && not (List.member key order)) fields

        rows =
            List.filterMap
                (\( key, value ) ->
                    let
                        rendered =
                            formatField key value
                    in
                    if String.isEmpty rendered then
                        Nothing

                    else if key == "message" then
                        Just (p [ class "event-message" ] [ text rendered ])

                    else
                        Just (div [] [ strong [] [ text (fieldLabel key ++ ": ") ], text rendered ])
                )
                ordered
    in
    if List.isEmpty rows then
        text
            (if String.isEmpty kind then
                valueText details

             else
                ""
            )

    else
        div [ class "event-details" ] rows


fieldLabel : String -> String
fieldLabel key =
    case key of
        "speaker" ->
            "Interlocutor"

        "card" ->
            "Tarjeta"

        "door" ->
            "Puerta"

        "from" ->
            "Desde"

        "to" ->
            "Hacia"

        "result" ->
            "Resultado"

        "module" ->
            "Módulo"

        "people" ->
            "Personas detectadas"

        "sensor" ->
            "Sensor"

        "celsius" ->
            "Temperatura"

        "affected" ->
            "Módulos afectados"

        "readings" ->
            "Consumo por módulo"

        "note" ->
            "Nota"

        _ ->
            String.replace "_" " " key


formatField : String -> Encode.Value -> String
formatField key value =
    let
        raw =
            valueText value
    in
    case key of
        "celsius" ->
            if String.isEmpty raw then
                ""

            else
                raw ++ " °C"

        "result" ->
            case raw of
                "OK" ->
                    "Autorizado"

                "DENEGADO" ->
                    "Denegado"

                _ ->
                    raw

        "readings" ->
            Decode.decodeValue
                (Decode.list
                    (Decode.map2
                        (\location kw -> location ++ " · " ++ String.fromFloat kw ++ " kW")
                        (Decode.field "module" Decode.string)
                        (Decode.field "kw" Decode.float)
                    )
                )
                value
                |> Result.map (String.join " / ")
                |> Result.withDefault raw

        _ ->
            raw


valueText : Encode.Value -> String
valueText value =
    Decode.decodeValue valueTextDecoder value
        |> Result.withDefault ""


valueTextDecoder : Decode.Decoder String
valueTextDecoder =
    Decode.oneOf
        [ Decode.string
        , Decode.map String.fromFloat Decode.float
        , Decode.map (\flag -> if flag then "Sí" else "No") Decode.bool
        , Decode.null ""
        , Decode.lazy (\_ -> Decode.map (String.join ", ") (Decode.list valueTextDecoder))
        , Decode.lazy
            (\_ ->
                Decode.keyValuePairs valueTextDecoder
                    |> Decode.map
                        (List.map (\( key, value ) -> fieldLabel key ++ ": " ++ value)
                            >> String.join "; "
                        )
            )
        ]
