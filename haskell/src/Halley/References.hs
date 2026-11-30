{-# LANGUAGE OverloadedStrings #-}

module Halley.References
    ( parsePersonnel
    , parseStation
    , validateAccess
    ) where

import Data.Text (Text)
import qualified Data.Text as T
import Halley.Types

-- Estos archivos usan campos sin comillas ni comas internas.
-- Se rechazan comillas para evitar interpretar mal otro formato CSV.
splitFields :: Text -> Either Text [Text]
splitFields line
    | T.any (== '"') line =
        Left "Formato CSV con comillas no soportado."
    | otherwise =
        Right (map T.strip (T.splitOn "," line))

parseModule :: Text -> Either Text ModuleCode
parseModule value =
    case value of
        "COM"   -> Right COM
        "DOR"   -> Right DOR
        "LAB-A" -> Right LAB_A
        "LAB-B" -> Right LAB_B
        "GEN"   -> Right GEN
        "RAD"   -> Right RAD
        "ALM"   -> Right ALM
        "EXT"   -> Right EXT
        _       -> Left ("Modulo desconocido: " <> value)

parseReader :: Text -> Either Text Bool
parseReader "si" = Right True
parseReader "no" = Right False
parseReader value =
    Left ("Valor de lector desconocido: " <> value)

requireFields :: [Text] -> Either Text ()
requireFields fields
    | any T.null fields = Left "Hay campos obligatorios vacios."
    | otherwise = Right ()

parsePersonnelRow :: Text -> Either Text PersonnelEntry
parsePersonnelRow line = do
    fields <- splitFields line
    case fields of
        [card, name, role, access] -> do
            requireFields fields
            pure PersonnelEntry
                { personnelCard = CardId card
                , personnelName = name
                , personnelRole = role
                , personnelAccess = map DoorId (T.words access)
                }
        _ -> Left "Se esperaban cuatro campos de personal."

parseStationRow :: Text -> Either Text StationDoor
parseStationRow line = do
    fields <- splitFields line
    case fields of
        [door, first, second, reader] -> do
            requireFields fields
            module1 <- parseModule first
            module2 <- parseModule second
            hasReader <- parseReader reader
            if module1 == module2
                then Left "Una puerta no puede conectar el mismo modulo."
                else pure StationDoor
                    { stationDoorId = DoorId door
                    , stationModule1 = module1
                    , stationModule2 = module2
                    , stationHasReader = hasReader
                    }
        _ -> Left "Se esperaban cuatro campos de estacion."

parseReference
    :: [Text]
    -> (a -> Text)
    -> (Text -> Either Text a)
    -> Text
    -> ReferenceResult a
parseReference expectedHeader getKey parseRow input =
    case zip [1 ..] (T.lines (T.dropWhile (== '\xfeff') input)) of
        [] ->
            ReferenceResult []
                [ReferenceProblem 1 "" "Archivo vacio: falta el encabezado."]
        ((headerNumber, header) : rows) ->
            case splitFields header of
                Right fields | fields == expectedHeader ->
                    collect [] [] [] rows
                _ ->
                    ReferenceResult []
                        [ReferenceProblem headerNumber header
                            "Encabezado inesperado; no se interpretaron las filas."]
  where
    collect _ entries problems [] =
        ReferenceResult (reverse entries) (reverse problems)

    collect seen entries problems ((number, original) : rest) =
        case parseRow original of
            Left reason ->
                collect seen entries
                    (ReferenceProblem number original reason : problems)
                    rest
            Right entry ->
                let key = getKey entry
                in if key `elem` seen
                    then collect seen entries
                        (ReferenceProblem number original
                            ("Identificador repetido: " <> key) : problems)
                        rest
                    else collect (key : seen) (entry : entries) problems rest

parsePersonnel :: Text -> ReferenceResult PersonnelEntry
parsePersonnel =
    parseReference
        ["tarjeta", "nombre", "cargo", "accesos"]
        (\entry -> case personnelCard entry of CardId value -> value)
        parsePersonnelRow

parseStation :: Text -> ReferenceResult StationDoor
parseStation =
    parseReference
        ["puerta", "modulo_1", "modulo_2", "lector_tarjeta"]
        (\entry -> case stationDoorId entry of DoorId value -> value)
        parseStationRow
-- Comprueba relaciones entre referencias sin modificar sus entradas.
validateAccess :: [PersonnelEntry] -> [StationDoor] -> [Text]
validateAccess personnel doors =
    [ "La tarjeta " <> cardText (personnelCard person)
        <> " tiene permiso para una puerta inexistente: "
        <> doorText access
    | person <- personnel
    , access <- personnelAccess person
    , access `notElem` knownDoors
    ]
  where
    knownDoors = map stationDoorId doors

    cardText (CardId value) = value
    doorText (DoorId value) = value