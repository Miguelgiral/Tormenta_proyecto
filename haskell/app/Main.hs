{-# LANGUAGE OverloadedStrings #-}

module Main (main) where

import Control.Exception (IOException, catch)
import Data.Aeson (Value, encode, object, (.=))
import qualified Data.ByteString as BS
import qualified Data.ByteString.Lazy.Char8 as BL
import qualified Data.Text as T
import qualified Data.Text.Encoding as TE
import Data.Time
    (Day, defaultTimeLocale, parseTimeM, toGregorian)
import System.Environment (getArgs)
import System.Exit (exitFailure)
import System.FilePath ((</>))
import System.IO (hSetBinaryMode, stdout)

import Halley.Cards
import Halley.Energy
import Halley.Json
import Halley.Logbook
import Halley.Presence
import Halley.Radio
import Halley.References
import Halley.Temperature
import Halley.Timeline
import Halley.Types

main :: IO ()
main = do
    hSetBinaryMode stdout True
    run `catch` reportError

reportError :: IOException -> IO ()
reportError exception = do
    BL.putStrLn (encode (object
        [ "status" .= ("error" :: String)
        , "message" .= show exception
        ]))
    exitFailure

run :: IO ()
run = do
    args <- getArgs
    case args of
        [directory, dateText] ->
            case parseTimeM True defaultTimeLocale
                "%Y-%m-%d" dateText :: Maybe Day of
                    Just day -> integrate directory day
                    Nothing -> ioError (userError
                        "Fecha invalida; utilizar AAAA-MM-DD.")
        _ ->
            ioError (userError
                "Uso: halley-integrador DIRECTORIO AAAA-MM-DD")

integrate :: FilePath -> Day -> IO ()
integrate directory day = do
    personnelBytes <- BS.readFile (directory </> "personal.csv")
    stationBytes <- BS.readFile (directory </> "estacion.csv")

    personnelText <- decodeSource personnelBytes
    stationText <- decodeSource stationBytes

    let personnelResult = parsePersonnel personnelText
        stationResult = parseStation stationText
        people = referenceEntries personnelResult
        doors = referenceEntries stationResult
        referenceErrors =
            map (T.pack . show) (referenceProblems personnelResult)
            ++ map (T.pack . show) (referenceProblems stationResult)
            ++ validateAccess people doors

    if null referenceErrors
        then pure ()
        else ioError (userError
            (T.unpack (T.intercalate "\n" referenceErrors)))

    cards <- BS.readFile (directory </> "tarjetas.csv")
    presence <- BS.readFile (directory </> "presencia.csv")
    temperature <- BS.readFile (directory </> "temperatura.csv")
    energy <- BS.readFile (directory </> "energia.json")
    radio <- BS.readFile (directory </> "radio.txt")
    logbook <- BS.readFile (directory </> "bitacora.txt")

    let (year, _, _) = toGregorian day
        sources =
            [ parseCards (SourceId "tarjetas") cards
            , parsePresence day (SourceId "presencia") presence
            , parseTemperature (SourceId "temperatura") temperature
            , parseEnergy (SourceId "energia") energy
            , parseRadio day (SourceId "radio") radio
            , parseLogbook year (SourceId "bitacora") logbook
            ]
        timeline = buildTimeline sources
        result = object
            [ "protocol_version" .= (1 :: Int)
            , "status" .= ("ok" :: String)
            , "context_date" .= day
            , "references" .= object
                [ "personnel" .= map personnelJson people
                , "doors" .= map doorJson doors
                ]
            , "sources" .= map integrationJson sources
            , "timeline" .= map eventJson (timelineEvents timeline)
            , "undated" .= map eventJson (timelineUndated timeline)
            , "issues" .= map issueJson (timelineIssues timeline)
            ]

    BL.putStrLn (encode result)

decodeSource :: BS.ByteString -> IO T.Text
decodeSource bytes =
    case TE.decodeUtf8' bytes of
        Left reason -> ioError (userError (show reason))
        Right value -> pure value

personnelJson :: PersonnelEntry -> Value
personnelJson person =
    let CardId card = personnelCard person
    in object
        [ "card" .= card
        , "name" .= personnelName person
        , "role" .= personnelRole person
        , "access" .=
            [value | DoorId value <- personnelAccess person]
        ]

doorJson :: StationDoor -> Value
doorJson door =
    let DoorId code = stationDoorId door
    in object
        [ "code" .= code
        , "from" .= moduleName (stationModule1 door)
        , "to" .= moduleName (stationModule2 door)
        , "reader" .= stationHasReader door
        ]

moduleName :: ModuleCode -> String
moduleName LAB_A = "LAB-A"
moduleName LAB_B = "LAB-B"
moduleName value = show value