{-# LANGUAGE OverloadedStrings #-}

module Halley.Live (parseLive) where

import Data.Aeson
    (Object, Value, eitherDecodeStrict', withObject, (.:))
import Data.Aeson.Types (Parser, parseEither)
import qualified Data.ByteString as BS
import Data.Text (Text)
import qualified Data.Text as T
import Data.Time (UTCTime)
import Data.Time.Clock.POSIX (posixSecondsToUTCTime)
import Data.Time.Format.ISO8601 (iso8601ParseM)
import Halley.Types

parseLive :: SourceId -> BS.ByteString -> IntegrationResult
parseLive source bytes =
    case eitherDecodeStrict' bytes >>= parseEither parseReading of
        Left reason ->
            IntegrationResult source "live-0.1.0" records []
                [IntegrationIssue Corruption
                    (T.pack reason)
                    "Lectura original conservada; no genera evento."
                    (SourceTarget source) []]

        Right (timestamp, originalTime, payload) ->
            IntegrationResult source "live-0.1.0" records
                [NormalizedEvent
                    (EventId (sourceText <> ":event"))
                    (TemporalInterpretation
                        (ExactTime timestamp)
                        (Just originalTime)
                        ["Lectura sintetica o transmitida; tiempo interpretado en UTC."])
                    payload
                    (EvidenceOrigin recordId [])]
                []
  where
    sourceText = case source of SourceId value -> value
    recordId = RecordId (sourceText <> ":document")

    records =
        if BS.null bytes
            then []
            else
                [OriginalRecord recordId source
                    (ByteRange 0 (fromIntegral (BS.length bytes)))
                    (Just "$")]

parseReading :: Value -> Parser (UTCTime, Text, EventData)
parseReading = withObject "lectura en vivo" $ \fields -> do
    ident <- fields .: "reading_id" :: Parser Text

    if T.null (T.strip ident)
        then fail "Identificador de lectura vacio."
        else pure ()

    kind <- fields .: "type" :: Parser Text
    payload <- fields .: "payload"

    case kind of
        "temperatura" ->
            withObject "temperatura" parseTemperature payload

        "presencia" ->
            withObject "presencia" (\values -> do
                (timestamp, originalTime) <- parseTimestamp values
                locationText <- values .: "modulo"
                location <- parseModule locationText
                count <- values .: "personas" :: Parser Int

                if count < 0
                    then fail "Cantidad de personas negativa."
                    else pure
                        ( timestamp
                        , originalTime
                        , PresenceReading location count
                        )) payload

        "tarjetas" ->
            withObject "tarjetas" (\values -> do
                (timestamp, originalTime) <- parseTimestamp values
                card <- values .: "tarjeta"
                door <- values .: "puerta"
                fromText <- values .: "desde"
                toText <- values .: "hacia"
                resultText <- values .: "resultado" :: Parser Text

                if T.null (T.strip card) || T.null (T.strip door)
                    then fail "Tarjeta o puerta vacia."
                    else pure ()

                fromModule <- parseModule fromText
                toModule <- parseModule toText

                result <- case resultText of
                    "OK" -> pure AccessGranted
                    "DENEGADO" -> pure AccessDenied
                    _ -> fail "Resultado de acceso desconocido."

                pure
                    ( timestamp
                    , originalTime
                    , CardAccess (CardId card) (DoorId door)
                        fromModule toModule result
                    )) payload

        _ ->
            fail "Tipo de lectura en vivo desconocido."

parseTemperature
    :: Object
    -> Parser (UTCTime, Text, EventData)
parseTemperature fields = do
    epoch <- fields .: "epoch" :: Parser Integer
    sensor <- fields .: "sensor" :: Parser Text
    celsius <- fields .: "celsius" :: Parser Double

    if epoch < 0 || epoch > 253402300799
        then fail "Epoch fuera del intervalo admitido."
        else pure ()

    if sensor `notElem` ["T-ALM", "T-EXT"]
        then fail "Sensor desconocido."
        else pure ()

    if isNaN celsius || isInfinite celsius
        then fail "Temperatura no finita."
        else pure
            ( posixSecondsToUTCTime (fromInteger epoch)
            , T.pack (show epoch)
            , TemperatureReading sensor celsius
            )

parseTimestamp
    :: Object
    -> Parser (UTCTime, Text)
parseTimestamp fields = do
    original <- fields .: "fecha_hora"

    case iso8601ParseM (T.unpack original) :: Maybe UTCTime of
        Just timestamp -> pure (timestamp, original)
        Nothing -> fail "Fecha UTC invalida."

parseModule :: Text -> Parser ModuleCode
parseModule value =
    case value of
        "COM" -> pure COM
        "DOR" -> pure DOR
        "LAB-A" -> pure LAB_A
        "LAB-B" -> pure LAB_B
        "GEN" -> pure GEN
        "RAD" -> pure RAD
        "ALM" -> pure ALM
        "EXT" -> pure EXT
        _ -> fail ("Modulo desconocido: " <> T.unpack value)