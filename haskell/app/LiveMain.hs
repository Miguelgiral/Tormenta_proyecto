{-# LANGUAGE OverloadedStrings #-}

module Main (main) where

import Control.Exception (IOException, catch)
import Data.Aeson (encode, object, (.=))
import qualified Data.ByteString as BS
import qualified Data.ByteString.Lazy.Char8 as BL
import qualified Data.Text as T
import System.Environment (getArgs)
import System.Exit (exitFailure)
import System.IO (hSetBinaryMode, stdout)

import Halley.Json
import Halley.Live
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
        [filename, sourceKey] -> do
            bytes <- BS.readFile filename

            let result = parseLive (SourceId (T.pack sourceKey)) bytes
                timeline = buildTimeline [result]

            BL.putStrLn (encode (object
                [ "protocol_version" .= (1 :: Int)
                , "status" .= ("ok" :: String)
                , "sources" .= [integrationJson result]
                , "timeline" .= map eventJson (timelineEvents timeline)
                , "undated" .= map eventJson (timelineUndated timeline)
                , "issues" .= map issueJson (timelineIssues timeline)
                ]))
        _ ->
            ioError (userError
                "Uso: halley-live ARCHIVO IDENTIFICADOR_FUENTE")