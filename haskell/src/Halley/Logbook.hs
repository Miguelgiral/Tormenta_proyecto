{-# LANGUAGE OverloadedStrings #-}

module Halley.Logbook (parseLogbook) where

import qualified Data.ByteString as BS
import Data.Text (Text)
import qualified Data.Text as T
import Data.Time
    ( Day, UTCTime(..), addDays, addUTCTime
    , defaultTimeLocale, parseTimeM
    )
import Halley.SourceLines
import Halley.Types

parseLogbook :: Integer -> SourceId -> BS.ByteString -> IntegrationResult
parseLogbook year source bytes =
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
                | T.null (T.strip raw) ->
                    Right Nothing
                | sourceLineNumber line == 1
                    && "BITÁCORA DEL JEFE DE ESTACIÓN"
                        `T.isPrefixOf`
                        T.strip (T.dropWhile (== '\xfeff') raw) ->
                            Right Nothing
                | otherwise -> Just <$> parseRow year raw

    eventsFor line =
        case interpret line of
            Right (Just (temporal, message, _)) ->
                [NormalizedEvent
                    (EventId (identifier line "logbook"))
                    temporal
                    (LogbookEntry message)
                    (EvidenceOrigin (recordId line) [])]
            _ -> []

    issuesFor line =
        case interpret line of
            Left reason ->
                [IntegrationIssue FormatProblem reason
                    "Linea conservada; no incorporada como evento."
                    (RecordTarget (recordId line)) []]
            Right (Just (_, _, True)) ->
                [IntegrationIssue Ambiguity
                    "Hora aproximada sin margen de incertidumbre definido."
                    "Se conserva la fecha y la hora textual; no se inventa un intervalo."
                    (RecordTarget (recordId line)) []]
            Right Nothing ->
                case sourceLineContent line of
                    Right raw | T.null (T.strip raw) ->
                        [IntegrationIssue FormatProblem
                            "Linea sin contenido significativo."
                            "Conservada como registro original; no genera evento."
                            (RecordTarget (recordId line)) []]
                    _ -> []
            _ -> []

parseRow
    :: Integer
    -> Text
    -> Either Text (TemporalInterpretation, Text, Bool)
parseRow year raw = do
    let text = T.strip raw
        (dateText, separator) = T.breakOn " - " text
        dateWithYear = dateText <> "/" <> T.pack (show year)

    day <- case parseTimeM True defaultTimeLocale
        "%d/%m/%Y" (T.unpack dateWithYear) :: Maybe Day of
            Just value -> Right value
            Nothing -> Left "Fecha de bitacora invalida."

    if T.null separator
        then Left "Falta el separador de la entrada."
        else Right ()

    let body = T.drop 3 separator
        (label, punctuation) = T.breakOn "." body
        (_, commaAndTime) = T.breakOn "," label
        timeText = T.strip (T.drop 1 commaAndTime)
        midnight = UTCTime day 0
        nextDay = UTCTime (addDays 1 day) 0
        assumptions =
            ["Anio proporcionado por el contexto; hora UTC."]

    if T.null punctuation
        then Left "Falta el texto de la entrada."
        else
            if T.null commaAndTime
                then Right
                    ( TemporalInterpretation
                        (TimeInterval DayPrecision midnight nextDay)
                        (Just dateText)
                        assumptions
                    , body
                    , False
                    )
                else do
                    let approximate = "aprox" `T.isInfixOf` timeText
                        clockText = T.takeWhile (/= ' ') timeText
                        fullTime = dateWithYear <> " " <> clockText

                    timestamp <- case parseTimeM True defaultTimeLocale
                        "%d/%m/%Y %H:%M" (T.unpack fullTime)
                            :: Maybe UTCTime of
                                Just value -> Right value
                                Nothing -> Left "Hora de bitacora invalida."

                    let interpreted =
                            if approximate
                                then UnknownTime
                                else TimeInterval MinutePrecision
                                    timestamp (addUTCTime 60 timestamp)

                    Right
                        ( TemporalInterpretation interpreted
                            (Just (dateText <> " " <> timeText))
                            assumptions
                        , body
                        , approximate
                        )