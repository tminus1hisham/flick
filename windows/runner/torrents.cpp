#include "torrents.h"

#include <flutter/standard_method_codec.h>

#include <chrono>
#include <filesystem>
#include <fstream>
#include <stdexcept>
#include <string>
#include <vector>

#include <windows.h>
#include <shlobj.h>

#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>

#include <map>

#include <libtorrent/add_torrent_params.hpp>
#include <libtorrent/alert.hpp>
#include <libtorrent/download_priority.hpp>
#include <libtorrent/magnet_uri.hpp>
#include <libtorrent/session.hpp>
#include <libtorrent/session_params.hpp>
#include <libtorrent/settings_pack.hpp>
#include <libtorrent/torrent_flags.hpp>
#include <libtorrent/torrent_handle.hpp>
#include <libtorrent/torrent_info.hpp>
#include <libtorrent/torrent_status.hpp>

using flutter::EncodableList;
using flutter::EncodableMap;
using flutter::EncodableValue;

namespace {

// A failure the Dart side tells apart by code ("gone", "magnet").
struct ChannelError : std::runtime_error {
  ChannelError(std::string code, const std::string& message) : std::runtime_error(message), code(std::move(code)) {}
  std::string code;
};

// Where the DHT routing table is kept between launches: the app's roaming folder, beside shared_preferences.
std::filesystem::path DhtFile() {
  PWSTR roaming = nullptr;
  std::filesystem::path file;
  if (SUCCEEDED(::SHGetKnownFolderPath(FOLDERID_RoamingAppData, 0, nullptr, &roaming))) {
    file = std::filesystem::path(roaming) / L"dev.local" / L"flick" / L"torrent-dht.dat";
  }
  ::CoTaskMemFree(roaming);
  return file;
}

const EncodableValue& Arg(const EncodableMap& args, const char* key) {
  auto it = args.find(EncodableValue(key));
  if (it == args.end()) throw ChannelError("args", std::string("missing ") + key);
  return it->second;
}

// Dart ints arrive as int32 or int64 depending on size.
int64_t Int(const EncodableValue& v) {
  if (auto i = std::get_if<int32_t>(&v)) return *i;
  if (auto l = std::get_if<int64_t>(&v)) return *l;
  throw ChannelError("args", "expected an int");
}

}  // namespace

// Calls arrive on the platform thread, one at a time.
struct Torrents::Impl {
  using Result = std::unique_ptr<flutter::MethodResult<EncodableValue>>;
  explicit Impl(flutter::BinaryMessenger* messenger);
  ~Impl();
  EncodableValue Handle(const std::string& method, const EncodableMap& args);
  lt::session& Session();
  lt::torrent_handle& Find(const EncodableMap& args);

  std::unique_ptr<flutter::MethodChannel<EncodableValue>> channel_;
  // Started on the first add, so the firewall prompt and the listen sockets wait until a torrent is played.
  std::unique_ptr<lt::session> session_;
  std::map<int, lt::torrent_handle> torrents_;

  // Only the DHT routing table is kept (no torrents, settings or peer ids), so the first torrent after a
  // launch needn't bootstrap from nothing. Saved on shutdown and, from Handle(), every 10 minutes.
  void SaveDht();
  std::filesystem::path dht_file_ = DhtFile();
  std::chrono::steady_clock::time_point last_dht_save_ = std::chrono::steady_clock::now();
  int next_id_ = 1;
};

Torrents::Torrents(flutter::BinaryMessenger* messenger) : impl_(std::make_unique<Impl>(messenger)) {}
Torrents::~Torrents() = default;

Torrents::Impl::Impl(flutter::BinaryMessenger* messenger)
    : channel_(std::make_unique<flutter::MethodChannel<EncodableValue>>(
          messenger, "flick/libtorrent", &flutter::StandardMethodCodec::GetInstance())) {
  channel_->SetMethodCallHandler([this](const flutter::MethodCall<EncodableValue>& call, Result result) {
    static const EncodableMap none;
    const auto* args = std::get_if<EncodableMap>(call.arguments());
    try {
      result->Success(Handle(call.method_name(), args ? *args : none));
    } catch (const ChannelError& e) {
      result->Error(e.code, e.what());
    } catch (const std::exception& e) {
      result->Error("libtorrent", e.what());
    }
  });
}

Torrents::Impl::~Impl() {
  channel_->SetMethodCallHandler(nullptr);
  // Quits without waiting for trackers to acknowledge the stop, so closing the window is not held up.
  if (session_) {
    SaveDht();
    lt::session_proxy proxy = session_->abort();
    session_.reset();
  }
}

lt::session& Torrents::Impl::Session() {
  if (!session_) {
    lt::settings_pack pack;
    pack.set_int(lt::settings_pack::alert_mask, lt::alert_category::error);
    // A stopped torrent counts as finished, and libtorrent then drops its seeds and won't redial them for 60 s.
    // Keeping them makes a reopen, or the next episode of a season pack, start at once (Torrents.kt engine()).
    pack.set_bool(lt::settings_pack::close_redundant_connections, false);
    lt::session_params params(std::move(pack));
    // Only the DHT state is loaded; the pack above stays in charge. A missing or corrupt file reads as empty.
    std::ifstream in(dht_file_, std::ios::binary);
    if (in) {
      const std::vector<char> buf((std::istreambuf_iterator<char>(in)), std::istreambuf_iterator<char>());
      params.dht_state = lt::read_session_params(buf, lt::session_handle::save_dht_state).dht_state;
    }
    session_ = std::make_unique<lt::session>(std::move(params));
    last_dht_save_ = std::chrono::steady_clock::now();
  }
  return *session_;
}

void Torrents::Impl::SaveDht() {
  last_dht_save_ = std::chrono::steady_clock::now();
  if (!session_ || dht_file_.empty()) return;
  try {
    const auto flags = lt::session_handle::save_dht_state;
    const auto buf = lt::write_session_params_buf(session_->session_state(flags), flags);
    auto tmp = dht_file_;
    tmp += L".tmp";
    std::filesystem::create_directories(dht_file_.parent_path());
    {
      std::ofstream out(tmp, std::ios::binary | std::ios::trunc);
      out.write(buf.data(), static_cast<std::streamsize>(buf.size()));
      if (!out.good()) return;
    }
    std::filesystem::rename(tmp, dht_file_);  // replaces the old file in one step
  } catch (const std::exception&) {
    // Best effort: the next save tries again.
  }
}

lt::torrent_handle& Torrents::Impl::Find(const EncodableMap& args) {
  auto it = torrents_.find(static_cast<int>(Int(Arg(args, "id"))));
  if (it == torrents_.end() || !it->second.is_valid()) throw ChannelError("gone", "torrent was removed");
  return it->second;
}

EncodableValue Torrents::Impl::Handle(const std::string& method, const EncodableMap& args) {
  if (session_ && std::chrono::steady_clock::now() - last_dht_save_ > std::chrono::minutes(10)) SaveDht();
  if (method == "add") {
    lt::error_code ec;
    lt::add_torrent_params p = lt::parse_magnet_uri(std::get<std::string>(Arg(args, "magnet")), ec);
    if (ec) throw ChannelError("magnet", ec.message());
    const auto& dir = std::get<std::string>(Arg(args, "dir"));
    std::filesystem::create_directories(std::filesystem::u8path(dir));
    p.save_path = dir;
    // Nothing downloads until the Dart engine prioritizes a file.
    p.flags |= lt::torrent_flags::default_dont_download | lt::torrent_flags::duplicate_is_error;
    p.flags &= ~(lt::torrent_flags::auto_managed | lt::torrent_flags::paused);
    lt::torrent_handle th = Session().add_torrent(std::move(p), ec);
    if (ec) throw ChannelError("libtorrent", ec.message());
    const int id = next_id_++;
    torrents_[id] = th;
    return EncodableValue(id);
  }
  if (method == "metadata") {
    auto ti = Find(args).torrent_file();
    if (!ti) return EncodableValue();
    const auto& fs = ti->layout();
    std::vector<uint8_t> hashes;
    if (ti->v1()) {
      hashes.reserve(static_cast<size_t>(ti->num_pieces()) * 20);
      for (lt::piece_index_t p(0); p < lt::piece_index_t(ti->num_pieces()); ++p) {
        const lt::sha1_hash h = ti->hash_for_piece(p);
        hashes.insert(hashes.end(), h.begin(), h.end());
      }
    }
    EncodableList files;
    for (lt::file_index_t i : fs.file_range()) {
      files.push_back(EncodableMap{
          {EncodableValue("index"), EncodableValue(static_cast<int>(i))},
          {EncodableValue("path"), EncodableValue(fs.file_path(i))},
          {EncodableValue("offset"), EncodableValue(static_cast<int64_t>(fs.file_offset(i)))},
          {EncodableValue("size"), EncodableValue(static_cast<int64_t>(fs.file_size(i)))},
          {EncodableValue("pad"), EncodableValue(fs.pad_file_at(i))},
      });
    }
    return EncodableMap{
        {EncodableValue("name"), EncodableValue(ti->name())},
        {EncodableValue("pieceLength"), EncodableValue(ti->piece_length())},
        {EncodableValue("numPieces"), EncodableValue(ti->num_pieces())},
        {EncodableValue("totalSize"), EncodableValue(static_cast<int64_t>(ti->total_size()))},
        {EncodableValue("v1"), EncodableValue(ti->v1())},
        {EncodableValue("hashes"), EncodableValue(std::move(hashes))},
        {EncodableValue("files"), EncodableValue(std::move(files))},
    };
  }
  if (method == "status") {
    const lt::torrent_status s = Find(args).status();
    return EncodableMap{
        {EncodableValue("peers"), EncodableValue(s.num_peers)},
        {EncodableValue("rate"), EncodableValue(s.download_rate)},
        {EncodableValue("hasMetadata"), EncodableValue(s.has_metadata)},
        {EncodableValue("error"), s.errc ? EncodableValue(s.errc.message()) : EncodableValue()},
    };
  }
  if (method == "pieces") {
    const lt::torrent_status s = Find(args).status(lt::torrent_handle::query_pieces);
    std::vector<uint8_t> have(static_cast<size_t>(s.pieces.size()));
    for (lt::piece_index_t p(0); p < s.pieces.end_index(); ++p) have[static_cast<int>(p)] = s.pieces.get_bit(p) ? 1 : 0;
    return EncodableValue(std::move(have));
  }
  if (method == "prioritize") {
    auto& th = Find(args);
    auto ti = th.torrent_file();
    if (!ti) return EncodableValue();
    // Every file at default, so boundary pieces land in real files and can be hash-verified, not in the part file;
    // piece priorities then limit the download to the ranges asked for.
    th.prioritize_files(std::vector<lt::download_priority_t>(ti->num_files(), lt::default_priority));
    std::vector<lt::download_priority_t> pieces(ti->num_pieces(), lt::dont_download);
    const auto& ranges = std::get<EncodableList>(Arg(args, "ranges"));
    for (const auto& r : ranges) {
      const auto& pair = std::get<EncodableList>(r);
      for (int64_t p = Int(pair.at(0)); p <= Int(pair.at(1)) && p < ti->num_pieces(); ++p) {
        if (p >= 0) pieces[static_cast<size_t>(p)] = lt::default_priority;
      }
    }
    th.prioritize_pieces(pieces);
    if (!ranges.empty()) {
      th.set_flags(lt::torrent_flags::sequential_download);
      th.resume();
    }
    return EncodableValue();
  }
  if (method == "deadlines") {
    auto& th = Find(args);
    if (std::get<bool>(Arg(args, "clear"))) th.clear_piece_deadlines();
    for (const auto& d : std::get<EncodableList>(Arg(args, "set"))) {
      const auto& pair = std::get<EncodableList>(d);
      th.set_piece_deadline(lt::piece_index_t(static_cast<int>(Int(pair.at(0)))), static_cast<int>(Int(pair.at(1))));
    }
    return EncodableValue();
  }
  if (method == "remove") {
    auto it = torrents_.find(static_cast<int>(Int(Arg(args, "id"))));
    if (it == torrents_.end()) return EncodableValue();
    if (it->second.is_valid()) {
      it->second.pause();
      Session().remove_torrent(it->second, std::get<bool>(Arg(args, "deleteFiles")) ? lt::session_handle::delete_files
                                                                                  : lt::remove_flags_t{});
    }
    torrents_.erase(it);
    return EncodableValue();
  }
  if (method == "pause") {
    Find(args).pause();
    return EncodableValue();
  }
  if (method == "holdStream") {
    auto it = torrents_.find(static_cast<int>(Int(Arg(args, "id"))));
    if (it == torrents_.end() || !it->second.is_valid()) return EncodableValue(false);
    if (std::get<bool>(Arg(args, "on"))) it->second.pause(); else it->second.resume();
    return EncodableValue(true);
  }
  if (method == "mobileData") return EncodableValue(static_cast<int64_t>(-1));
  if (method == "recheck") {
    Find(args).force_recheck();
    return EncodableValue();
  }
  if (method == "downloadEnvironment") {
    const auto dir = std::filesystem::u8path(std::get<std::string>(Arg(args, "dir")));
    const auto space = std::filesystem::space(dir);
    int64_t used = 0;
    for (const auto& entry : std::filesystem::recursive_directory_iterator(dir)) {
      if (entry.is_regular_file() && !entry.is_symlink()) used += static_cast<int64_t>(entry.file_size());
    }
    return EncodableMap{
      {EncodableValue("free"), EncodableValue(static_cast<int64_t>(space.available))},
      {EncodableValue("used"), EncodableValue(used)},
      {EncodableValue("allowed"), EncodableValue(true)},
      {EncodableValue("wifiOnly"), EncodableValue(false)},
    };
  }
  throw ChannelError("unimplemented", "unknown method " + method);
}
