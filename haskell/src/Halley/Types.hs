module Halley.Types where

import Data.Text (Text)
import Data.Time (UTCTime)

-- Identificadores separados para evitar confundir entidades.
newtype SourceId = SourceId Text
    deriving (Eq, Ord, Show)

newtype RecordId = RecordId Text
    deriving (Eq, Ord, Show)

newtype EventId = EventId Text
    deriving (Eq, Ord, Show)

newtype PersonId = PersonId Text
    deriving (Eq, Ord, Show)

newtype CardId = CardId Text
    deriving (Eq, Ord, Show)

newtype DoorId = DoorId Text
    deriving (Eq, Ord, Show)

data ModuleCode
    = COM
    | DOR
    | LAB_A
    | LAB_B
    | GEN
    | RAD
    | ALM
    | EXT
    deriving (Eq, Ord, Show)

data SourceKind
    = CardsSource
    | RadioSource
    | EnergySource
    | PresenceSource
    | TemperatureSource
    | LogbookSource
    | PersonnelReference
    | StationReference
    deriving (Eq, Ord, Show)

-- Fin exclusivo: incluye start y excluye end.
-- Su validez se comprobará al construir registros.
data ByteRange = ByteRange
    { byteStart :: Integer
    , byteEnd :: Integer
    }
    deriving (Eq, Show)

data OriginalRecord = OriginalRecord
    { originalRecordId :: RecordId
    , originalSourceId :: SourceId
    , originalRange :: ByteRange
    , originalJsonPath :: Maybe Text
    }
    deriving (Eq, Show)

data TimePrecision
    = MinutePrecision
    | ApproximatePrecision
    deriving (Eq, Show)

-- Las fechas exactas y los intervalos son casos distintos.
-- Una hora desconocida no se sustituye por una fecha inventada.
data EventTime
    = ExactTime UTCTime
    | TimeInterval TimePrecision UTCTime UTCTime
    | UnknownTime
    deriving (Eq, Show)

data TemporalInterpretation = TemporalInterpretation
    { interpretedTime :: EventTime
    , originalTimeText :: Maybe Text
    , temporalAssumptions :: [Text]
    }
    deriving (Eq, Show)

data AccessResult
    = AccessGranted
    | AccessDenied
    deriving (Eq, Show)

-- Cada tipo conserva los datos relevantes de su fuente.
data EventData
    = CardAccess CardId DoorId ModuleCode ModuleCode AccessResult
    | RadioMessage Text Text
    | EnergyReading [(ModuleCode, Double)]
    | PowerCut [ModuleCode] (Maybe Text)
    | PowerRestored
    | PresenceReading ModuleCode Int
    | PresenceUnavailable
    | TemperatureReading Text Double
    | LogbookEntry Text
    deriving (Eq, Show)

-- El origen siempre contiene al menos un registro.
data EvidenceOrigin = EvidenceOrigin RecordId [RecordId]
    deriving (Eq, Show)

data NormalizedEvent = NormalizedEvent
    { normalizedEventId :: EventId
    , normalizedTime :: TemporalInterpretation
    , normalizedData :: EventData
    , normalizedOrigin :: EvidenceOrigin
    }
    deriving (Eq, Show)

data IssueCategory
    = Corruption
    | Duplication
    | Ambiguity
    | Inconsistency
    | Contradiction
    | FormatProblem
    deriving (Eq, Show)

data IssueTarget
    = RecordTarget RecordId
    | EventTarget EventId
    | SourceTarget SourceId
    deriving (Eq, Show)

data IntegrationIssue = IntegrationIssue
    { issueCategory :: IssueCategory
    , issueDescription :: Text
    , issueTreatment :: Text
    , issueTarget :: IssueTarget
    , issueRelatedTargets :: [IssueTarget]
    }
    deriving (Eq, Show)

data IntegrationResult = IntegrationResult
    { resultSourceId :: SourceId
    , resultNormalizerVersion :: Text
    , resultRecords :: [OriginalRecord]
    , resultEvents :: [NormalizedEvent]
    , resultIssues :: [IntegrationIssue]
    }
    deriving (Eq, Show)
-- Referencias interpretadas desde personal.csv y estacion.csv.
data PersonnelEntry = PersonnelEntry
    { personnelCard :: CardId
    , personnelName :: Text
    , personnelRole :: Text
    , personnelAccess :: [DoorId]
    }
    deriving (Eq, Show)

data StationDoor = StationDoor
    { stationDoorId :: DoorId
    , stationModule1 :: ModuleCode
    , stationModule2 :: ModuleCode
    , stationHasReader :: Bool
    }
    deriving (Eq, Show)

-- Conserva la línea de origen y el motivo de cada rechazo.
data ReferenceProblem = ReferenceProblem
    { referenceLineNumber :: Int
    , referenceOriginalLine :: Text
    , referenceProblemReason :: Text
    }
    deriving (Eq, Show)

data ReferenceResult a = ReferenceResult
    { referenceEntries :: [a]
    , referenceProblems :: [ReferenceProblem]
    }
    deriving (Eq, Show)