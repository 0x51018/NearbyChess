#!/bin/zsh
# Fetches Stockfish 17.1 sources and its two NNUE networks into third_party/ (not committed).
set -eu
cd "$(dirname "$0")/../.."
mkdir -p third_party/nets
[[ -d third_party/stockfish ]] || git clone -q --depth 1 --branch sf_17.1 \
  https://github.com/official-stockfish/Stockfish.git third_party/stockfish
for net in nn-1c0000000000.nnue nn-37f18f62d772.nnue; do
  [[ -s third_party/nets/$net ]] || curl -sSfL -o third_party/nets/$net "https://tests.stockfishchess.org/api/nn/$net"
done
echo STOCKFISH_READY
