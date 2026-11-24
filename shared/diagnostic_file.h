/*
    Copyright (c) 2026 Alex Fabri
    https://crtplus.fromhelloworld.com
    https://github.com/hotbit9

    This file is part of CRT Plus.

    CRT Plus is free software: you can redistribute it and/or modify
    it under the terms of the GNU General Public License as published by
    the Free Software Foundation, either version 3 of the License, or
    (at your option) any later version.

    CRT Plus is distributed in the hope that it will be useful,
    but WITHOUT ANY WARRANTY; without even the implied warranty of
    MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
    GNU General Public License for more details.

    You should have received a copy of the GNU General Public License
    along with CRT Plus.  If not, see <http://www.gnu.org/licenses/>.
*/

// Private diagnostic files shared by the app and terminal widget.
#pragma once
#include <cerrno>
#include <cstdlib>
#include <fcntl.h>
#include <string>
#include <sys/stat.h>
#include <unistd.h>

namespace diagnostic {
inline std::string directory() {
    const char *override_dir = getenv("CRT_SESSIOND_SOCKET_DIR");
    return override_dir && *override_dir ? override_dir : "/tmp/crt-plus-" + std::to_string(getuid());
}

inline int open_directory(const std::string &path) {
    if (mkdir(path.c_str(), 0700) != 0 && errno != EEXIST) return -1;
    int fd = open(path.c_str(), O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
    if (fd < 0) return -1;
    struct stat st;
    if (fstat(fd, &st) != 0 || st.st_uid != getuid() || fchmod(fd, 0700) != 0) {
        close(fd);
        return -1;
    }
    return fd;
}

inline int open_file(const std::string &path, bool exclusive = false) {
    const auto slash = path.rfind('/');
    if (slash == std::string::npos) return -1;
    int dir = open_directory(path.substr(0, slash));
    if (dir < 0) return -1;
    int fd = openat(dir, path.substr(slash + 1).c_str(),
                    O_WRONLY | O_CREAT | O_APPEND | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK |
                    (exclusive ? O_EXCL : 0), 0600);
    close(dir);
    if (fd < 0) return -1;
    struct stat st;
    if (fstat(fd, &st) != 0 || !S_ISREG(st.st_mode) || st.st_uid != getuid() ||
        st.st_nlink != 1 || fchmod(fd, 0600) != 0) {
        close(fd);
        return -1;
    }
    return fd;
}
inline std::string path(const std::string &name) { return directory() + "/" + name; }
}
