{-# LANGUAGE OverloadedStrings #-}

module Halley.Cards (parseCards) where

import qualified Data.ByteString as BS
import Data.Text (Text)
import qualified Data.Text as T
import Data.Time (UTCTime, defaultTimeLocale, parseTimeM)
import Halley.SourceLines
import Halley.Types

parseCards :: SourceId -> BS.ByteString -> IntegrationResult
parseCards source bytes =
    IntegrationResult
        { resultSourceId = source
        , resultNormalizerVersion = "0.1.0"
        , resultRecords = records
        , resultEvents = reverse events
        , resultIssues = reverse issues
        }
  where
    linesFound = splitSourceLines bytes
    records = map original linesFound
    (_, events, issues) = foldl process ([], [], []) linesFound

    recordId line =
        case source of
            SourceId value ->
                RecordId (value <> ":line:" <> numberText line)

    eventId line =
        case source of
            SourceId value ->
                EventId (value <> ":card:" <> numberText line)

    numberText = T.pack . show . sourceLineNumber

    original line =
        OriginalRecord
            (recordId line) source (sourceLineRange line) Nothing

    problem category line reason =
        IntegrationIssue
            category
            reason
            "Registro conservado; no incorporado como evento."
            (RecordTarget (recordId line))
            []

    process (seen, accepted, problems) line =
        case sourceLineContent line of
            Left reason ->
                ( seen
                , accepted
                , problem Corruption line reason : problems
                )

            Right raw
                | sourceLineNumber line == 1
                    && T.strip (T.dropWhile (== '\xfeff') raw) == header ->
                        (seen, accepted, problems)

                | otherwise ->
                    case parseRow raw of
                        Left reason ->
                            ( seen
                            , accepted
                            , problem FormatProblem line reason : problems
                            )

                        Right (timestamp, payload) ->
                            case lookup (timestamp, payload) seen of
                                Just previous ->
                                    let duplicate =
                                            (problem Duplication line
                                                "Registro de tarjeta duplicado.")
                                            { issueRelatedTargets =
                                                [RecordTarget previous]
                                            }
                                    in (seen, accepted, duplicate : problems)

                                Nothing ->
                                    let
                                        temporal = TemporalInterpretation
                                            { interpretedTime =
                                                ExactTime timestamp
                                            , originalTimeText =
                                                Just (T.strip
                                                    (T.takeWhile (/= ',') raw))
                                            , temporalAssumptions =
                                                [ "Hora interpretada en UTC segun el enunciado."
                                                ]
                                            }

                                        event = NormalizedEvent
                                            { normalizedEventId = eventId line
                                            , normalizedTime = temporal
                                            , normalizedData = payload
                                            , normalizedOrigin =
                                                EvidenceOrigin
                                                    (recordId line) []
                                            }
                                    in
                                        ( ((timestamp, payload), recordId line)
                                            : seen
                                        , event : accepted
                                        , problems
                                        )

    header = "fecha_hora,tarjeta,puerta,desde,hacia,resultado"

parseRow :: Text -> Either Text (UTCTime, EventData)
parseRow raw =
    case map T.strip (T.splitOn "," raw) of
        [timeText, card, door, fromText, toText, resultText] -> do
            timestamp <-
                case parseTimeM True defaultTimeLocale
                    "%Y-%m-%dT%H:%M:%S" (T.unpack timeText) of
                    Just value -> Right value
                    Nothing -> Left "Fecha de tarjeta invalida."

            if T.null card || T.null door
                then Left "Tarjeta o puerta vacia."
                else Right ()

            fromModule <- parseModule fromText
            toModule <- parseModule toText

            result <-
                case resultText of
                    "OK" -> Right AccessGranted
                    "DENEGADO" -> Right AccessDenied
                    _ -> Left "Resultado de acceso desconocido."

            pure
                ( timestamp
                , CardAccess
                    (CardId card)
                    (DoorId door)
                    fromModule
                    toModule
                    result
                )

        _ ->
            Left "Se esperaban seis campos; posible fila corrupta o unida."

parseModule :: Text -> Either Text ModuleCode
parseModule value =
    case value of
        "COM" -> Right COM
        "DOR" -> Right DOR
        "LAB-A" -> Right LAB_A
        "LAB-B" -> Right LAB_B
        "GEN" -> Right GEN
        "RAD" -> Right RAD
        "ALM" -> Right ALM
        "EXT" -> Right EXT
        _ -> Left ("Modulo desconocido: " <> value)