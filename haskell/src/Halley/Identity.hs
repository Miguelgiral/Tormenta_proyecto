{-# LANGUAGE OverloadedStrings #-}

module Halley.Identity
    ( IdentityResolution(..)
    , resolveSpeaker
    ) where

import Data.Text (Text)
import qualified Data.Text as T
import Halley.Types

-- Resuelve etiquetas de emisor, no autentica quién habló.
-- CardId identifica al titular en las referencias actuales;
-- no significa que esa tarjeta se utilizara en la transmisión.
data IdentityResolution
    = ResolvedSpeaker CardId Text Text
    | PossibleSpeakers [(CardId, Text)] Text
    | UnknownSpeaker Text
    deriving (Eq, Show)

resolveSpeaker :: [PersonnelEntry] -> Text -> IdentityResolution
resolveSpeaker personnel raw =
    case matchingNames of
        [person] ->
            resolved person "Nombre completo o apellido unico en personal.csv."

        first : second : rest ->
            PossibleSpeakers
                (map candidate (first : second : rest))
                "La etiqueta coincide con varias personas."

        [] ->
            resolveAlias
  where
    label = normalize raw

    matchingNames =
        filter matchesName personnel

    matchesName person =
        let fullName = normalize (personnelName person)
        in label == fullName
            || case reverse (T.words fullName) of
                surname : _ -> label == surname
                [] -> False

    candidate person =
        (personnelCard person, personnelName person)

    resolved person reason =
        ResolvedSpeaker
            (personnelCard person)
            (personnelName person)
            reason

    resolveAlias
        | label == "jefe" =
            case filter
                ((== "jefe de estación") . normalize . personnelRole)
                personnel of
                    [person] ->
                        resolved person
                            "Alias de cargo: jefe de estacion."
                    [] ->
                        UnknownSpeaker raw
                    people ->
                        PossibleSpeakers (map candidate people)
                            "Varias personas tienen el cargo indicado."

        | label == "luka" =
            case filter
                ((== "lucas petrov") . normalize . personnelName)
                personnel of
                    [] ->
                        UnknownSpeaker raw
                    people ->
                        PossibleSpeakers (map candidate people)
                            "Luka es un posible alias de Lucas Petrov; equivalencia no confirmada."

        | otherwise =
            UnknownSpeaker raw

normalize :: Text -> Text
normalize = T.toCaseFold . T.unwords . T.words