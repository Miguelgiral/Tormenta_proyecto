{-# LANGUAGE OverloadedStrings #-}

module Halley.Json
    ( integrationJson
    , eventJson
    , issueJson
    ) where

import Data.Aeson (Value, object, toJSON, (.=))
import Halley.Types

integrationJson :: IntegrationResult -> Value
integrationJson result =
    object
        [ "source_id" .= sourceValue (resultSourceId result)
        , "normalizer_version" .= resultNormalizerVersion result
        , "records" .= map recordJson (resultRecords result)
        , "events" .= map eventJson (resultEvents result)
        , "issues" .= map issueJson (resultIssues result)
        ]

recordJson :: OriginalRecord -> Value
recordJson record =
    object
        [ "record_id" .= recordValue (originalRecordId record)
        , "source_id" .= sourceValue (originalSourceId record)
        , "byte_start" .= byteStart (originalRange record)
        , "byte_end" .= byteEnd (originalRange record)
        , "json_path" .= originalJsonPath record
        ]

eventJson :: NormalizedEvent -> Value
eventJson event =
    object
        [ "event_id" .= eventValue (normalizedEventId event)
        , "time" .= timeJson (normalizedTime event)
        , "data" .= dataJson (normalizedData event)
        , "record_ids" .= originValues (normalizedOrigin event)
        ]

timeJson :: TemporalInterpretation -> Value
timeJson temporal =
    object
        [ "value" .= value
        , "original_text" .= originalTimeText temporal
        , "assumptions" .= temporalAssumptions temporal
        ]
  where
    value = case interpretedTime temporal of
        ExactTime timestamp ->
            object
                [ "kind" .= ("exact" :: String)
                , "at" .= timestamp
                ]

        TimeInterval precision start end ->
            object
                [ "kind" .= ("interval" :: String)
                , "precision" .= precisionValue precision
                , "start" .= start
                , "end_exclusive" .= end
                ]

        UnknownTime ->
            object ["kind" .= ("unknown" :: String)]

precisionValue :: TimePrecision -> String
precisionValue DayPrecision = "day"
precisionValue MinutePrecision = "minute"
precisionValue ApproximatePrecision = "approximate"

dataJson :: EventData -> Value
dataJson payload =
    case payload of
        CardAccess (CardId card) (DoorId door) from to result ->
            object
                [ "type" .= ("card_access" :: String)
                , "card" .= card
                , "door" .= door
                , "from" .= moduleValue from
                , "to" .= moduleValue to
                , "result" .= accessValue result
                ]

        RadioMessage speaker message ->
            object
                [ "type" .= ("radio_message" :: String)
                , "speaker" .= speaker
                , "message" .= message
                ]

        EnergyReading readings ->
            object
                [ "type" .= ("energy_reading" :: String)
                , "readings" .=
                    [ object
                        [ "module" .= moduleValue location
                        , "kw" .= amount
                        ]
                    | (location, amount) <- readings
                    ]
                ]

        PowerCut affected note ->
            object
                [ "type" .= ("power_cut" :: String)
                , "affected" .= map moduleValue affected
                , "note" .= note
                ]

        PowerRestored ->
            object ["type" .= ("power_restored" :: String)]

        PresenceReading location count ->
            object
                [ "type" .= ("presence_reading" :: String)
                , "module" .= moduleValue location
                , "people" .= count
                ]

        PresenceUnavailable ->
            object ["type" .= ("presence_unavailable" :: String)]

        TemperatureReading sensor celsius ->
            object
                [ "type" .= ("temperature_reading" :: String)
                , "sensor" .= sensor
                , "celsius" .= celsius
                ]

        LogbookEntry message ->
            object
                [ "type" .= ("logbook_entry" :: String)
                , "message" .= message
                ]

issueJson :: IntegrationIssue -> Value
issueJson issue =
    object
        [ "category" .= categoryValue (issueCategory issue)
        , "description" .= issueDescription issue
        , "treatment" .= issueTreatment issue
        , "target" .= targetJson (issueTarget issue)
        , "related_targets" .= map targetJson (issueRelatedTargets issue)
        ]

targetJson :: IssueTarget -> Value
targetJson target =
    case target of
        SourceTarget ident ->
            object
                [ "kind" .= ("source" :: String)
                , "id" .= sourceValue ident
                ]
        RecordTarget ident ->
            object
                [ "kind" .= ("record" :: String)
                , "id" .= recordValue ident
                ]
        EventTarget ident ->
            object
                [ "kind" .= ("event" :: String)
                , "id" .= eventValue ident
                ]

categoryValue :: IssueCategory -> String
categoryValue Corruption = "corruption"
categoryValue Duplication = "duplication"
categoryValue Ambiguity = "ambiguity"
categoryValue Inconsistency = "inconsistency"
categoryValue Contradiction = "contradiction"
categoryValue FormatProblem = "format"

accessValue :: AccessResult -> String
accessValue AccessGranted = "OK"
accessValue AccessDenied = "DENEGADO"

moduleValue :: ModuleCode -> String
moduleValue LAB_A = "LAB-A"
moduleValue LAB_B = "LAB-B"
moduleValue value = show value

sourceValue :: SourceId -> Value
sourceValue (SourceId value) = toJSON value

recordValue :: RecordId -> Value
recordValue (RecordId value) = toJSON value

eventValue :: EventId -> Value
eventValue (EventId value) = toJSON value

originValues :: EvidenceOrigin -> [Value]
originValues (EvidenceOrigin first rest) =
    map recordValue (first : rest)