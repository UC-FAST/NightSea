#ifndef NIGHTSEA_SMB_BRIDGE_H
#define NIGHTSEA_SMB_BRIDGE_H

#include <cstdint>
#include <map>
#include <mutex>
#include <string>
#include <vector>

enum SmbErrorCode : int32_t {
  SMB_ERR_NETWORK = 1,
  SMB_ERR_AUTH = 2,
  SMB_ERR_NOT_FOUND = 3,
  SMB_ERR_UNSUPPORTED = 4,
  SMB_ERR_TIMEOUT = 5,
  SMB_ERR_IO = 6,
  SMB_ERR_PROTOCOL = 7,
  SMB_ERR_DNS = 8,
  SMB_ERR_COLLISION = 9,
  SMB_ERR_CANCELLED = 10
};

struct SmbError {
  int32_t code = SMB_ERR_PROTOCOL;
  std::string message = "smb operation failed";
};

struct SmbEntryInfo {
  std::string name;
  bool isDirectory = false;
  uint64_t size = 0;
  int64_t modifiedAtSec = 0;
};

struct SmbStatInfo {
  bool isDirectory = false;
  uint64_t size = 0;
  int64_t modifiedAtSec = 0;
};

struct SmbSdkContext;

class SmbSession {
 public:
  SmbSession();
  ~SmbSession();
  SmbSession(const SmbSession&) = delete;
  SmbSession& operator=(const SmbSession&) = delete;

  bool connect(const std::string& host, int32_t port, const std::string& username,
    const std::string& password, const std::string& share, const std::string& basePath,
    int32_t timeoutSec, SmbError& err);
  bool stat(const std::string& path, SmbStatInfo& out, SmbError& err);
  bool list(const std::string& path, std::vector<SmbEntryInfo>& out, SmbError& err);
  bool openRead(const std::string& path, int64_t& fileId, uint64_t& size, SmbError& err);
  bool openWrite(const std::string& path, int64_t& fileId, SmbError& err);
  bool read(int64_t fileId, uint64_t offset, uint32_t maxLength,
    std::vector<uint8_t>& out, SmbError& err);
  bool write(int64_t fileId, uint64_t offset, const uint8_t* data, uint32_t length,
    uint32_t& written, SmbError& err);
  bool closeFile(int64_t fileId, SmbError& err);
  bool mkdir(const std::string& path, bool& created, SmbError& err);
  bool rename(const std::string& sourcePath, const std::string& destPath, SmbError& err);
  bool unlink(const std::string& path, SmbError& err);
  void shutdown();

 private:
  SmbSdkContext* sdk_ = nullptr;
  void* ctx_ = nullptr;
  std::mutex mutex_;
  bool closed_ = false;
  std::map<int64_t, void*> files_;
  int64_t nextFileId_ = 1;

  void fillError(const char* operation, int rc, SmbError& err);
  bool ensureOpen(SmbError& err);
  uint32_t maxReadSize();
  uint32_t maxWriteSize();
};

#endif
