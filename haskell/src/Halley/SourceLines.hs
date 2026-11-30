module Halley.SourceLines
    ( SourceLine(..)
    , splitSourceLines
    ) where

import qualified Data.ByteString as BS
import Data.Text (Text)
import qualified Data.Text as T
import qualified Data.Text.Encoding as TE
import Halley.Types (ByteRange(..))

data SourceLine = SourceLine
    { sourceLineNumber :: Int
    , sourceLineRange :: ByteRange
    , sourceLineContent :: Either Text Text
    }
    deriving (Eq, Show)

-- Los rangos incluyen los terminadores de línea originales.
-- El texto interpretado excluye LF y el CR anterior, si existe.
splitSourceLines :: BS.ByteString -> [SourceLine]
splitSourceLines = go 1 0
  where
    go number offset remaining
        | BS.null remaining = []
        | otherwise =
            let
                (body, suffix) = BS.break (== 10) remaining
                hasNewline = not (BS.null suffix)
                consumed = BS.length body + if hasNewline then 1 else 0
                next = if hasNewline then BS.drop 1 suffix else BS.empty
                withoutCR =
                    if hasNewline && not (BS.null body)
                        && BS.last body == 13
                    then BS.init body
                    else body
                decoded =
                    case TE.decodeUtf8' withoutCR of
                        Left problem -> Left (T.pack (show problem))
                        Right value -> Right value
                current = SourceLine
                    { sourceLineNumber = number
                    , sourceLineRange =
                        ByteRange offset (offset + fromIntegral consumed)
                    , sourceLineContent = decoded
                    }
            in current : go
                (number + 1)
                (offset + fromIntegral consumed)
                next