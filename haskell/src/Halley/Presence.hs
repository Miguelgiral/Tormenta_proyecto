{-# LANGUAGE OverloadedStrings #-}

module Halley.Presence (parsePresence) where

import qualified Data.ByteString as BS
import Data.Text (Text)
import qualified Data.Text as T
import Data.Time
    (Day, UTCTime(..), addUTCTime, secondsToDiffTime)
import Text.Read (readMaybe)
import Halley.RecoveredLines
import Halley.SourceLines
import Halley.Types

parsePresence :: Day -> SourceId -> BS.ByteString -> IntegrationResult
parsePresence day source bytes =
    IntegrationResult
        { resultSourceId = source
        , resultNormalizerVersion = "0.2.0"
        , resultRecords = map original fragments
        , resultEvents = concatMap eventsFor fragments
        , resultIssues =
            recoveryIssues PresenceSource source bytes
                ++ concatMap issuesFor fragments
        }
  where
    fragments = recoveredLines PresenceSource bytes

    identifier line suffix =
        case source of
            SourceId value ->
                value <> ":" <> suffix <> ":"
                    <> T.pack (show (byteStart (sourceLineRange line)))

    recordId line = RecordId (identifier line "record")

    original line =
        OriginalRecord
            (recordId line) source (sourceLineRange line) Nothing

    interpret line =
        case sourceLineContent line of
            Left reason -> Left reason
            Right raw
                | sourceLineNumber line == 1
                    && T.strip (T.dropWhile (== '\xfeff') raw)
                        == "hora;modulo;personas" ->
                            Right Nothing
                | otherwise -> Just <$> parseRow day raw

    eventsFor line =
        case interpret line of
            Right (Just (temporal, payload, _)) ->
                [NormalizedEvent
                    (EventId (identifier line "presence"))
                    temporal payload
                    (EvidenceOrigin (recordId line) [])]
            _ -> []

    issuesFor line =
        case interpret line of
            Left reason ->
                [IntegrationIssue FormatProblem reason
                    "Registro conservado; no incorporado como evento."
                    (RecordTarget (recordId line)) []]

            Right (Just (_, _, True)) ->
                [IntegrationIssue FormatProblem
                    "El modulo LAB_B se interpreto como LAB-B."
                    "Alias normalizado sin modificar el registro original."
                    (RecordTarget (recordId line)) []]

            _ -> []

parseRow
    :: Day
    -> Text
    -> Either Text (TemporalInterpretation, EventData, Bool)
parseRow day raw =
    case map T.strip (T.splitOn ";" raw) of
        [hourText, location, countText] -> do
            timestamp <- parseHour day hourText

            let temporal = TemporalInterpretation
                    (TimeInterval MinutePrecision
                        timestamp (addUTCTime 60 timestamp))
                    (Just hourText)
                    ["Fecha proporcionada por el contexto; hora UTC."]

            if location == "*" && countText == "SIN_ENERGIA"
                then Right (temporal, PresenceUnavailable, False)
                else do
                    locationCode <- parseModule location

                    count <- case readMaybe (T.unpack countText) :: Maybe Int of
                        Just value | value >= 0 -> Right value
                        _ -> Left "Cantidad de personas invalida."

                    Right
                        ( temporal
                        , PresenceReading locationCode count
                        , location == "LAB_B"
                        )

        _ ->
            Left "Se esperaban tres campos de presencia."

parseHour :: Day -> Text -> Either Text UTCTime
parseHour day value =
    case T.splitOn "." value of
        [hours, minutes]
            | T.length hours == 2 && T.length minutes == 2 ->
                case (readMaybe (T.unpack hours) :: Maybe Int,
                      readMaybe (T.unpack minutes) :: Maybe Int) of
                    (Just h, Just m)
                        | h >= 0 && h < 24 && m >= 0 && m < 60 ->
                            Right (UTCTime day
                                (secondsToDiffTime
                                    (fromIntegral (h * 3600 + m * 60))))
                    _ -> Left "Hora de presencia invalida."

        _ -> Left "Se esperaba una hora HH.MM."

parseModule :: Text -> Either Text ModuleCode
parseModule value =
    case value of
        "COM" -> Right COM
        "DOR" -> Right DOR
        "LAB-A" -> Right LAB_A
        "LAB-B" -> Right LAB_B
        "LAB_B" -> Right LAB_B
        "GEN" -> Right GEN
        "RAD" -> Right RAD
        "ALM" -> Right ALM
        "EXT" -> Right EXT
        _ -> Left ("Modulo desconocido: " <> value)