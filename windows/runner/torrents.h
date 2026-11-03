#ifndef RUNNER_TORRENTS_H_
#define RUNNER_TORRENTS_H_

#include <flutter/binary_messenger.h>

#include <memory>

// MethodChannel "flick/libtorrent": the thin libtorrent bridge the Dart engine (lib/torrent_engine.dart) drives.
// The contract is design/windows-torrents.md. Built as its own library (see CMakeLists.txt): libtorrent and boost
// need exceptions and don't build under the runner's /W4 /WX, so no libtorrent header leaks out of torrents.cpp.
class Torrents {
 public:
  explicit Torrents(flutter::BinaryMessenger* messenger);
  ~Torrents();

 private:
  struct Impl;
  std::unique_ptr<Impl> impl_;
};

#endif  // RUNNER_TORRENTS_H_
