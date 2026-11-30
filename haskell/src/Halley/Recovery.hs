{-# LANGUAGE OverloadedStrings #-}

module Halley.Recovery
    ( RecoveredFragment(..)
    , recoverFragments
    ) where

import qualified Data.ByteString as BS
import qualified Data.ByteString.Char8 as BC
import Data.Text (Text)
import qualified Data.Text as T
import qualified Data.Text.Encoding as TE
import Halley.Types
import Data.Word (Word8)

-- Cada fragmento conserva su rango dentro de los bytes originales.
data RecoveredFragment = RecoveredFragment
    { fragmentRange :: ByteRange
    , fragmentText :: Either Text Text
    }
    deriving (Eq, Show)

-- Separa encabezados y registros reconocibles sin modificar la fuente.
-- Los espacios y terminadores permanecen dentro de los rangos.
recoverFragments :: SourceKind -> BS.ByteString -> [RecoveredFragment]
recoverFragments kind bytes =
    zipWith makeFragment boundaries (drop 1 boundaries)
  where
    size = BS.length bytes

    starts =
        [ index
        | index <- [1 .. size - 1]
        , isSeparator (BS.index bytes (index - 1))
        , beginsRecord kind (BS.drop index bytes)
        ]

    boundaries =
        if size == 0
            then []
            else 0 : starts ++ [size]

    makeFragment start end =
        RecoveredFragment
            (ByteRange (fromIntegral start) (fromIntegral end))
            (case TE.decodeUtf8'
                (BS.take (end - start) (BS.drop start bytes)) of
                    Left reason -> Left (T.pack (show reason))
                    Right value -> Right (T.strip value))

isSeparator :: Word8Like -> Bool
isSeparator value =
    value == 32 || value == 9 || value == 10 || value == 13

-- Alias local para el tipo de byte de ByteString.
type Word8Like = Word8

beginsRecord :: SourceKind -> BS.ByteString -> Bool
beginsRecord kind remaining =
    case kind of
        CardsSource ->
            let prefix = BC.unpack (BS.take 11 remaining)
            in case prefix of
                [a,b,c,d,'-',e,f,'-',g,h,'T'] ->
                    all digit [a,b,c,d,e,f,g,h]
                _ -> False

        PresenceSource ->
            case BC.unpack (BS.take 6 remaining) of
                [a,b,'.',c,d,';'] -> all digit [a,b,c,d]
                _ -> False

        TemperatureSource ->
            let (epoch, suffix) = BC.span digit remaining
            in BS.length epoch == 10
                && BC.isPrefixOf ",T-" suffix

        _ -> False

digit :: Char -> Bool
digit value = value >= '0' && value <= '9'