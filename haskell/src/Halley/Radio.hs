{-# LANGUAGE OverloadedStrings #-}

module Halley.Radio (parseRadio) where

import qualified Data.ByteString as BS
import Data.Text (Text)
import qualified Data.Text as T
import Data.Time
    (Day, UTCTime(..), addUTCTime, secondsToDiffTime)
import Text.Read (readMaybe)
import Halley.SourceLines
import Halley.Types

parseRadio :: Day -> SourceId -> BS.ByteString -> IntegrationResult
parseRadio day source bytes =
    IntegrationResult source "0.1.0"
        (map original sourceLines)
        (concatMap eventsFor sourceLines)
        (concatMap issuesFor sourceLines)
  where
    sourceLines = splitSourceLines bytes

    identifier line suffix =
        case source of
            SourceId value ->
                value <> ":" <> suffix <> ":"
                    <> T.pack (show (sourceLineNumber line))

    recordId line = RecordId (identifier line "line")

    original line =
        OriginalRecord (recordId line) source
            (sourceLineRange line) Nothing

    interpret line =
        case sourceLineContent line of
            Left reason -> Left reason
            Right raw
                | sourceLineNumber line == 1
                    && "TRANSCRIPCIÓN AUTOMÁTICA - CONSOLA DE RADIO"
                        `T.isPrefixOf`
                        T.strip (T.dropWhile (== '\xfeff') raw) ->
                            Right Nothing
                | otherwise -> Just <$> parseRow day raw

    eventsFor line =
        case interpret line of
            Right (Just (temporal, payload)) ->
                [NormalizedEvent
                    (EventId (identifier line "radio"))
                    temporal payload
                    (EvidenceOrigin (recordId line) [])]
            _ -> []

    issuesFor line =
        case interpret line of
            Left reason ->
                [IntegrationIssue FormatProblem reason
                    "Linea conservada; no incorporada como evento."
                    (RecordTarget (recordId line)) []]
            _ -> []

parseRow :: Day -> Text -> Either Text (TemporalInterpretation, EventData)
parseRow day raw = do
    let text = T.strip raw
        (hourPart, closing) = T.breakOn "]" text

    hourText <- case T.stripPrefix "[" hourPart of
        Just value | not (T.null closing) -> Right value
        _ -> Left "Se esperaba una hora entre corchetes."

    timestamp <- parseHour day hourText

    let remainder = T.strip (T.drop 1 closing)
        (speaker, separator) = T.breakOn ":" remainder
        message = T.strip (T.drop 1 separator)

    if T.null (T.strip speaker) || T.null separator || T.null message
        then Left "Falta el emisor o el mensaje de radio."
        else Right
            ( TemporalInterpretation
                (TimeInterval MinutePrecision
                    timestamp (addUTCTime 60 timestamp))
                (Just hourText)
                ["Fecha proporcionada por el contexto; hora UTC."]
            , RadioMessage (T.strip speaker) message
            )

parseHour :: Day -> Text -> Either Text UTCTime
parseHour day value =
    case T.splitOn ":" value of
        [hours, minutes]
            | T.length hours == 2 && T.length minutes == 2 ->
                case (readMaybe (T.unpack hours) :: Maybe Int,
                      readMaybe (T.unpack minutes) :: Maybe Int) of
                    (Just h, Just m)
                        | h >= 0 && h < 24 && m >= 0 && m < 60 ->
                            Right (UTCTime day
                                (secondsToDiffTime
                                    (fromIntegral (h * 3600 + m * 60))))
                    _ -> Left "Hora de radio invalida."
        _ -> Left "Se esperaba una hora HH:MM."