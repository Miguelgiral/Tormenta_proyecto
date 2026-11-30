module Halley.Validation
    ( makeByteRange
    , makeTimeInterval
    , makePresenceReading
    ) where

import Data.Time (UTCTime)
import Halley.Types

makeByteRange :: Integer -> Integer -> Either String ByteRange
makeByteRange start end
    | start < 0 =
        Left "El inicio del rango no puede ser negativo."
    | end <= start =
        Left "El fin debe ser mayor que el inicio."
    | otherwise =
        Right (ByteRange start end)

makeTimeInterval
    :: TimePrecision
    -> UTCTime
    -> UTCTime
    -> Either String EventTime
makeTimeInterval precision start end
    | end < start =
        Left "El intervalo temporal esta invertido."
    | otherwise =
        Right (TimeInterval precision start end)

makePresenceReading :: ModuleCode -> Int -> Either String EventData
makePresenceReading location count
    | count < 0 =
        Left "La cantidad de personas no puede ser negativa."
    | otherwise =
        Right (PresenceReading location count)
        