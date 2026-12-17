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

#include "file_save.h"

#include <algorithm>
#include <cerrno>
#include <climits>
#include <copyfile.h>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <fcntl.h>
#include <sys/acl.h>
#include <sys/stat.h>
#include <sys/xattr.h>
#include <unistd.h>

namespace {

// Quoted, for a message.
std::string quoted(const std::string &path) { return "\"" + path + "\""; }

// The folder `path` is in, as it is written.
std::string folder_of(const std::string &path) {
    const size_t slash = path.rfind('/');
    return slash == 0 || slash == std::string::npos ? "/" : path.substr(0, slash);
}

// Whether a symbolic link leads `path` elsewhere (Links). Looked for part by
// part: a real path that is written otherwise may differ in case or accents only.
// Each part is looked at as the system reads the path and as Qt cleans it
// (QDir::cleanPath), which takes a .. out with the part before it, there or not.
bool has_link(const std::string &path) {
    std::string clean;
    for (size_t start = 0, end; start < path.size(); start = end) {
        end = std::min(path.find('/', start + 1), path.size());
        const std::string part = path.substr(start, end - start);
        if (part == "/..") clean.erase(std::min(clean.rfind('/'), clean.size()));
        else if (part != "/" && part != "/.") clean += part;
        for (const std::string &way : {path.substr(0, end), clean}) {
            struct stat info;
            if (lstat(way.c_str(), &info) == 0 && S_ISLNK(info.st_mode) && strcasecmp(clean.c_str(), "/tmp") &&
                strcasecmp(clean.c_str(), "/var") && strcasecmp(clean.c_str(), "/etc"))
                return true;
        }
    }
    return false;
}

// `path`, led elsewhere by no symbolic link (has_link), without the links macOS
// itself makes: no link at all is then on the way (O_NOFOLLOW_ANY).
std::string without_own_links(const std::string &path) {
    for (const char *link : {"/tmp/", "/var/", "/etc/"})
        if (strncasecmp(path.c_str(), link, 5) == 0) return "/private" + path;
    return path;
}

// Where a symbolic link leads `path`: its real path, or, for a file not there yet,
// its folder's and its name. "" when there is no telling, errno saying why.
std::string real_place(const std::string &path) {
    struct stat info;
    const bool there = lstat(path.c_str(), &info) == 0;
    char real[PATH_MAX];
    if (!realpath((there ? path : folder_of(path)).c_str(), real)) return "";
    const std::string place = real;
    return there ? place : (place == "/" ? "" : place) + path.substr(path.rfind('/'));
}

} // namespace

// Where a save goes, as find() found it, with no symbolic link on the way: the
// system refuses one put there since (O_NOFOLLOW_ANY, RENAME_NOFOLLOW_ANY).
struct FileSave::Place {
    std::string target;
    bool exists = false;
};

bool FileSave::check_links(const std::string &path, std::string &problem) {
    if (!has_link(path)) return true;
    const std::string real = real_place(path);
    problem = real.empty() ? quoted(path) + " goes through a symbolic link, and the place it leads to was not found"
                           : "a symbolic link leads " + quoted(path) + " to " + quoted(real) +
                                 ": give that path, if that is the one meant";
    return false;
}

bool FileSave::find(const std::string &path, bool replace, Links links, Place &place, std::string &problem) {
    if (path.empty() || path[0] != '/' || path.find('\0') != std::string::npos) {
        problem = "path must be absolute, starting with /";
        return false;
    }
    const std::string folder = folder_of(path);
    struct stat info;
    if (stat(folder.c_str(), &info) != 0) {
        problem = errno == ENOENT || errno == ENOTDIR
                      ? "the folder " + quoted(folder) + " is not there; it is not created"
                      : "cannot read the folder " + quoted(folder) + ": " + strerror(errno);
        return false;
    }
    if (!S_ISDIR(info.st_mode)) {
        problem = quoted(folder) + " is not a folder";
        return false;
    }
    if (path.back() == '/') {
        problem = "path names a folder: give the file's path";
        return false;
    }

    place.target = without_own_links(path);
    place.exists = lstat(path.c_str(), &info) == 0;
    if (!place.exists && errno != ENOENT) {
        problem = "cannot write " + quoted(path) + ": " + strerror(errno);
        return false;
    }
    if (place.exists && S_ISLNK(info.st_mode) && stat(path.c_str(), &info) != 0) {
        problem = quoted(path) + " is a symbolic link to something that is not there";
        return false;
    }
    if (links == Links::Refuse) {
        if (!check_links(path, problem)) return false;
    } else if (has_link(path)) {
        place.target = real_place(path);
        if (place.target.empty()) {
            problem = "cannot write " + quoted(path) + ": " + strerror(errno);
            return false;
        }
    }
    if (place.exists) {
        if (S_ISDIR(info.st_mode)) {
            problem = "path is a folder: give the file's path";
            return false;
        }
        if (!S_ISREG(info.st_mode)) {
            problem = quoted(path) + " is not a regular file";
            return false;
        }
        if (!replace) {
            problem = "a file is there already: give replace true to write over it";
            return false;
        }
        // Replacing a file takes leave to write in its folder alone: one that
        // is read-only is left alone all the same.
        if (access(place.target.c_str(), W_OK) != 0) {
            problem = "cannot write " + quoted(place.target) + ": " + strerror(errno);
            return false;
        }
    }
    const std::string into = folder_of(place.target);
    if (access(into.c_str(), W_OK | X_OK) != 0) {
        problem = "cannot write in the folder " + quoted(into) + ": " + strerror(errno);
        return false;
    }
    return true;
}

bool FileSave::check(const std::string &path, bool replace, std::string &problem) {
    Place place;
    return find(path, replace, Links::Refuse, place, problem);
}

bool FileSave::open(const std::string &path, bool replace, std::string &problem, Links links, mode_t mode) {
    discard();
    m_size = 0;
    Place place;
    if (!find(path, replace, links, place, problem)) return false;
    m_target = place.target;
    m_replaces = place.exists;

    const std::string folder = folder_of(m_target);
    for (int tries = 0; m_fd < 0; ++tries) {
        char name[40];
        snprintf(name, sizeof(name), "/.crtplus-save-%08x%08x", arc4random(), arc4random());
        const std::string temporary = (folder == "/" ? "" : folder) + name;
        // Never an existing file, nor through a link put there. One to replace
        // another is the user's alone until it has that one's permissions.
        m_fd = ::open(temporary.c_str(), O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW_ANY | O_CLOEXEC,
                      m_replaces ? 0600 : mode);
        if (m_fd >= 0) {
            m_temporary = temporary;
        } else if (errno != EEXIST || tries == 10) {
            problem = "cannot write in the folder " + quoted(folder) + ": " + strerror(errno);
            return false;
        }
    }
    if (m_replaces && !take_attributes(problem)) {
        discard();
        return false;
    }
    return true;
}

// What the file being replaced has, given to the new one: its owner, its
// permissions and access list, and its extended attributes (Finder's tags).
// Not being able to give it the permissions is a failure: the new file could
// be open to more people than the old one was.
bool FileSave::take_attributes(std::string &problem) {
    const int old = ::open(m_target.c_str(), O_RDONLY | O_NOFOLLOW_ANY | O_CLOEXEC | O_NONBLOCK);
    struct stat info;
    bool ok = old >= 0 && fstat(old, &info) == 0;
    if (ok) {
        // Neither the owner nor the group can be kept for certain: another's
        // file that this user may write to becomes this user's, and a group
        // may be one this user is not in. The new file then has its folder's
        // group, which may do only what everyone could.
        mode_t mode = info.st_mode & 0777;
        if (fchown(m_fd, info.st_uid, info.st_gid) != 0 && fchown(m_fd, uid_t(-1), info.st_gid) != 0) {
            struct stat now;
            if (fstat(m_fd, &now) != 0 || now.st_gid != info.st_gid) mode &= 0707 | ((mode & 07) << 3);
        }
        fcopyfile(old, m_fd, nullptr, COPYFILE_XATTR);
        // The encoding of the text that was there, which the new one need not have.
        fremovexattr(m_fd, "com.apple.TextEncoding", 0);
        ok = (fcopyfile(old, m_fd, nullptr, COPYFILE_ACL) == 0 || errno == ENOTSUP) &&
             (fchmod(m_fd, mode) == 0 || errno == ENOTSUP);
    }
    if (!ok)
        problem = "cannot keep the permissions of " + quoted(m_target) + ": " + strerror(errno);
    if (old >= 0) ::close(old);
    return ok;
}

bool FileSave::write(const void *data, size_t size, std::string &problem) {
    const char *from = static_cast<const char *>(data);
    while (size > 0) {
        // One write() takes less than 2 GB.
        const ssize_t n = ::write(m_fd, from, size < (1u << 30) ? size : (1u << 30));
        if (n < 0 && errno == EINTR) continue;
        if (n <= 0) {
            problem = "cannot write " + quoted(m_target) + ": " + strerror(n < 0 ? errno : EIO);
            return false;
        }
        from += n;
        size -= size_t(n);
        m_size += uint64_t(n);
    }
    return true;
}

bool FileSave::close(std::string &problem) {
    // A network volume may only tell here that it is full.
    bool ok = m_fd >= 0 && fsync(m_fd) == 0;
    int why = errno;
    if (m_fd >= 0 && ::close(m_fd) != 0 && ok) {
        ok = false;
        why = errno;
    }
    m_fd = -1;
    if (!ok) problem = "cannot write " + quoted(m_target) + ": " + strerror(why);
    return ok;
}

bool FileSave::commit(std::string &problem) {
    if (m_replaces) {
        if (renamex_np(m_temporary.c_str(), m_target.c_str(), RENAME_NOFOLLOW_ANY) == 0) {
            m_temporary.clear();
            return true;
        }
        problem = "cannot write " + quoted(m_target) + ": " + strerror(errno);
        return false;
    }
    // Nothing was there: the move itself fails if something is now.
    int why = renamex_np(m_temporary.c_str(), m_target.c_str(), RENAME_EXCL | RENAME_NOFOLLOW_ANY) == 0 ? 0 : errno;
    if (why == ENOTSUP || why == EINVAL) {
        // A volume without that move: the name is taken first, as an empty
        // file only this can make, then moved over.
        const int taken = ::open(m_target.c_str(), O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW_ANY | O_CLOEXEC, 0666);
        why = taken >= 0 ? 0 : errno;
        if (taken >= 0) {
            ::close(taken);
            if (renamex_np(m_temporary.c_str(), m_target.c_str(), RENAME_NOFOLLOW_ANY) != 0) {
                why = errno;
                unlink(m_target.c_str());
            }
        }
    }
    if (why == 0) {
        m_temporary.clear();
        return true;
    }
    problem = why == EEXIST ? "another program has just put a file there"
                            : "cannot write " + quoted(m_target) + ": " + strerror(why);
    return false;
}

void FileSave::discard() {
    if (m_fd >= 0) ::close(m_fd);
    m_fd = -1;
    if (!m_temporary.empty() && unlink(m_temporary.c_str()) != 0 && errno != ENOENT) {
        // The access list it was given may deny deleting it: taken off first.
        if (const acl_t none = acl_init(1)) {
            acl_set_file(m_temporary.c_str(), ACL_TYPE_EXTENDED, none);
            acl_free(none);
        }
        unlink(m_temporary.c_str());
    }
    m_temporary.clear();
}
