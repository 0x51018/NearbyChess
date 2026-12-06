#ifndef STOCKFISH_BRIDGE_H
#define STOCKFISH_BRIDGE_H

#ifdef __cplusplus
extern "C" {
#endif

/// Starts Stockfish's UCI loop on a background thread (once per process).
/// `resourceDirectory` is where the .nnue files live; `onLine` receives every line Stockfish prints.
void sf_start(const char *resourceDirectory, void (*onLine)(const char *line));

/// Sends one UCI command (without the trailing newline).
void sf_send(const char *command);

#ifdef __cplusplus
}
#endif

#endif
