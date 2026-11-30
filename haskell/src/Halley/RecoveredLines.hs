{-# LANGUAGE OverloadedStrings #-}

module Halley.RecoveredLines
    ( recoveredLines
    , recoveryIssues
    ) where

import qualified Data.ByteString as BS
import Halley.Recovery
import Halley.SourceLines
import Halley.Types

-- sourceLineNumber identifica aquí la posición del fragmento,
-- no necesariamente una línea física. El rango conserva su origen.
recoveredLines :: SourceKind -> BS.ByteString -> [SourceLine]
recoveredLines kind bytes =
    zipWith convert [1 ..] (recoverFragments kind bytes)
  where
    convert number fragment =
        SourceLine
            { sourceLineNumber = number
            , sourceLineRange = fragmentRange fragment
            , sourceLineContent = fragmentText fragment
            }

recoveryIssues
    :: SourceKind
    -> SourceId
    -> BS.ByteString
    -> [IntegrationIssue]
recoveryIssues kind source bytes
    | physicalRanges == recoveredRanges = []
    | otherwise =
        [IntegrationIssue
            FormatProblem
            "Se reconstruyo la separacion de registros mediante sus marcas de inicio."
            "Los originales no cambian; cada fragmento conserva su rango de bytes. Los fragmentos se validan individualmente."
            (SourceTarget source)
            []]
  where
    physicalRanges = map sourceLineRange (splitSourceLines bytes)
    recoveredRanges = map fragmentRange (recoverFragments kind bytes)