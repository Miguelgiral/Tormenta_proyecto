{-# LANGUAGE OverloadedStrings #-}

module Halley.Temperature (parseTemperature) where

import qualified Data.ByteString as BS
import Data.Text (Text)
import qualified Data.Text as T
import Data.Time.Clock.POSIX (posixSecondsToUTCTime)
import Text.Read (readMaybe)
import Halley.RecoveredLines
import Halley.SourceLines
import Halley.Types

parseTemperature :: SourceId -> BS.ByteString -> IntegrationResult
parseTemperature source bytes =
    IntegrationResult
        { resultSourceId = source
        , resultNormalizerVersion = "0.2.0"
        , resultRecords = map original fragments
        , resultEvents = concatMap eventsFor fragments
        , resultIssues =
            recoveryIssues TemperatureSource source bytes
                ++ concatMap issuesFor fragments
        }
  where
    fragments = recoveredLines TemperatureSource bytes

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
                        == "epoch,sensor,celsius" ->
                            Right Nothing
                | otherwise -> Just <$> parseRow raw

    eventsFor line =
        case interpret line of
            Right (Just (temporal, payload)) ->
                [NormalizedEvent
                    (EventId (identifier line "temperature"))
                    temporal payload
                    (EvidenceOrigin (recordId line) [])]
            _ -> []

    issuesFor line =
        case interpret line of
            Left reason ->
                [IntegrationIssue FormatProblem reason
                    "Registro conservado; no incorporado como evento."
                    (RecordTarget (recordId line)) []]
            _ -> []

parseRow :: Text -> Either Text (TemporalInterpretation, EventData)
parseRow raw =
    case map T.strip (T.splitOn "," raw) of
        [epochText, sensor, celsiusText] -> do
            epoch <- case readMaybe (T.unpack epochText) :: Maybe Integer of
                Just value -> Right value
                Nothing -> Left "Epoch invalido: se esperaba un entero."

            if sensor == "T-ALM" || sensor == "T-EXT"
                then Right ()
                else Left ("Sensor desconocido: " <> sensor)

            celsius <- case readMaybe (T.unpack celsiusText) :: Maybe Double of
                Just value
                    | not (isNaN value || isInfinite value) ->
                        Right value
                _ -> Left "Temperatura invalida o no finita."

            let temporal = TemporalInterpretation
                    (ExactTime (posixSecondsToUTCTime (fromInteger epoch)))
                    (Just epochText)
                    ["Epoch interpretado como segundos POSIX en UTC."]

            Right (temporal, TemperatureReading sensor celsius)

        _ ->
            Left "Se esperaban tres campos de temperatura."