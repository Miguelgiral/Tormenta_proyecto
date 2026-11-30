{-# LANGUAGE OverloadedStrings #-}

module Halley.CrossChecks (crossSourceIssues) where

import Data.Text (Text)
import qualified Data.Text as T
import Data.Time (UTCTime, diffUTCTime)
import Halley.Types

crossSourceIssues :: [NormalizedEvent] -> [IntegrationIssue]
crossSourceIssues events =
    concatMap checkAnnouncement announcements
  where
    restorations =
        [ (event, timestamp)
        | event <- events
        , PowerRestored <- [normalizedData event]
        , Just timestamp <- [eventStart event]
        ]

    announcements =
        [ (event, timestamp)
        | event <- events
        , RadioMessage _ message <- [normalizedData event]
        , announcesRestoration message
        , Just timestamp <- [eventStart event]
        ]

    checkAnnouncement (announcement, announcedAt) =
        case nearbyRestorations announcedAt of
            [(restoration, restoredAt)]
                | abs (diffUTCTime announcedAt restoredAt) >= 60 ->
                    [IntegrationIssue
                        Inconsistency
                        ("El anuncio de restablecimiento por radio difiere "
                            <> T.pack
                                (show (diffUTCTime announcedAt restoredAt))
                            <> " del registro electrico.")
                        "Conservar ambas horas. Puede ser demora del anuncio o discrepancia; no corregir relojes automaticamente."
                        (EventTarget (normalizedEventId announcement))
                        [EventTarget (normalizedEventId restoration)]]
            _ -> []

    -- Ventana de asociación explícita, no corrección de relojes.
    -- Si hay varias restauraciones cercanas, no se elige una.
    nearbyRestorations announcedAt =
        filter
            (\(_, restoredAt) ->
                abs (diffUTCTime announcedAt restoredAt) <= 1800)
            restorations

announcesRestoration :: Text -> Bool
announcesRestoration message =
    any (`T.isInfixOf` normalized)
        ["volvió la energía", "volvio la energia"]
  where
    normalized = T.toCaseFold (T.unwords (T.words message))

eventStart :: NormalizedEvent -> Maybe UTCTime
eventStart event =
    case interpretedTime (normalizedTime event) of
        ExactTime timestamp -> Just timestamp
        TimeInterval _ start _ -> Just start
        UnknownTime -> Nothing