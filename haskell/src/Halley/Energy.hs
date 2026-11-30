{-# LANGUAGE OverloadedStrings #-}

module Halley.Energy (parseEnergy) where

import Data.Aeson
    (Value, eitherDecodeStrict', withObject, (.:), (.:?))
import Data.Aeson.Types (Parser, parseEither)
import qualified Data.ByteString as BS
import Data.Text (Text)
import qualified Data.Text as T
import Data.Time (UTCTime, defaultTimeLocale, parseTimeM)
import Halley.Types

parseEnergy :: SourceId -> BS.ByteString -> IntegrationResult
parseEnergy source bytes =
    case eitherDecodeStrict' bytes >>= parseEither parseDocument of
        Left reason ->
            IntegrationResult source "0.2.0" records []
                [IntegrationIssue Corruption (T.pack reason)
                    "Fuente conservada; documento JSON no interpretable."
                    (SourceTarget source) []]

        Right entries ->
            let results = zipWith interpret [0 :: Int ..] entries
            in IntegrationResult source "0.2.0" records
                [event | Right event <- results]
                [issue | Left issue <- results]
  where
    sourceText = case source of SourceId value -> value
    originalId = RecordId (sourceText <> ":document")

    records =
        if BS.null bytes
            then []
            else
                [OriginalRecord originalId source
                    (ByteRange 0 (fromIntegral (BS.length bytes)))
                    (Just "$")]

    interpret index value =
        let path = "$.registros[" <> T.pack (show index) <> "]"
        in case parseEither parseEntry value of
            Left reason ->
                Left (IntegrationIssue Corruption
                    (path <> ": " <> T.pack reason)
                    "Elemento conservado en la fuente; los demas se procesan."
                    (RecordTarget originalId) [])

            Right (timeText, timestamp, payload) ->
                Right (NormalizedEvent
                    (EventId (sourceText <> ":energy:"
                        <> T.pack (show index)))
                    (TemporalInterpretation (ExactTime timestamp)
                        (Just timeText)
                        ["Hora interpretada en UTC segun el enunciado."])
                    payload
                    (EvidenceOrigin originalId []))

parseDocument :: Value -> Parser [Value]
parseDocument = withObject "documento de energia" $ \fields -> do
    station <- fields .: "estacion" :: Parser Text
    if station /= "Halley-7"
        then fail "Estacion desconocida."
        else fields .: "registros"

parseEntry :: Value -> Parser (Text, UTCTime, EventData)
parseEntry = withObject "registro de energia" $ \fields -> do
    timeText <- fields .: "ts"

    timestamp <- case parseTimeM True defaultTimeLocale
        "%Y-%m-%dT%H:%M:%S" (T.unpack timeText) of
            Just value -> pure value
            Nothing -> fail "Fecha de energia invalida."

    kind <- fields .: "tipo" :: Parser Text

    payload <- case kind of
        "lectura" -> do
            consumption <- fields .: "consumo_kw"
            readings <- withObject "consumo por modulo"
                (\values ->
                    traverse
                        (\(name, location) -> do
                            amount <- values .: name
                            if isNaN amount
                                || isInfinite amount
                                || amount < 0
                                then fail "Consumo invalido."
                                else pure (location, amount))
                        [ ("COM", COM), ("DOR", DOR)
                        , ("LAB-A", LAB_A), ("LAB-B", LAB_B)
                        , ("GEN", GEN), ("RAD", RAD), ("ALM", ALM)
                        ])
                consumption
            pure (EnergyReading readings)

        "corte" -> do
            affected <- fields .: "afecta" :: Parser [Text]
            locations <- traverse parseModule affected
            note <- fields .:? "nota"
            pure (PowerCut locations note)

        "restablecido" ->
            pure PowerRestored

        _ ->
            fail "Tipo de registro de energia desconocido."

    pure (timeText, timestamp, payload)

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