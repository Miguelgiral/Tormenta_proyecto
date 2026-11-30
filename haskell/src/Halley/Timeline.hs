{-# LANGUAGE OverloadedStrings #-}

module Halley.Timeline
    ( Timeline(..)
    , buildTimeline
    ) where

import Data.List (sortOn)
import Data.Maybe (isNothing)
import Data.Time (UTCTime)
import Halley.CrossChecks (crossSourceIssues)
import Halley.Types

data Timeline = Timeline
    { timelineEvents :: [NormalizedEvent]
    , timelineUndated :: [NormalizedEvent]
    , timelineIssues :: [IntegrationIssue]
    }
    deriving (Eq, Show)

buildTimeline :: [IntegrationResult] -> Timeline
buildTimeline results =
    Timeline
        { timelineEvents = sortOn orderKey dated
        , timelineUndated = sortOn normalizedEventId undated
        , timelineIssues =
            concatMap resultIssues results
                ++ identifierIssues events
                ++ crossSourceIssues events
        }
  where
    events = concatMap resultEvents results
    dated =
        filter (not . isNothing . startTime . normalizedTime) events
    undated =
        filter (isNothing . startTime . normalizedTime) events

-- Orden de presentación; no demuestra precedencia
-- entre hechos cuyos intervalos se superponen.
orderKey :: NormalizedEvent -> (Maybe UTCTime, EventId)
orderKey event =
    (startTime (normalizedTime event), normalizedEventId event)

startTime :: TemporalInterpretation -> Maybe UTCTime
startTime temporal =
    case interpretedTime temporal of
        ExactTime timestamp -> Just timestamp
        TimeInterval _ start _ -> Just start
        UnknownTime -> Nothing

identifierIssues :: [NormalizedEvent] -> [IntegrationIssue]
identifierIssues = go []
  where
    go _ [] = []
    go seen (event : rest)
        | normalizedEventId event `elem` seen =
            IntegrationIssue
                Inconsistency
                "Identificador de evento repetido en la integracion conjunta."
                "Conservar eventos; resolver antes de publicar la revision."
                (EventTarget (normalizedEventId event))
                []
            : go seen rest
        | otherwise =
            go (normalizedEventId event : seen) rest