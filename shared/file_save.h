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

#ifndef CRT_FILE_SAVE_H
#define CRT_FILE_SAVE_H

#include <cstddef>
#include <cstdint>
#include <string>
#include <sys/types.h>

// A file saved, written whole or not at all: into a new file beside it, hidden
// and of a name of its own, moved into place once all of it is on the disk.
// Until commit() what was there stays as it was, and a FileSave that goes
// without one leaves nothing behind.
//
// Two programs share this file so that both keep to the same rules: crtplus, for
// save_file and the AI tools' settings it is set up in, and the app, for
// BROWSER_SAVE and the files in editor panes. crtplus keeps the paths AI tools give
// for other things to the rule for links too (check_links).
//
// Each call answers whether it could, with `problem` saying why not. One
// thread at a time, not always the same one.
class FileSave {
public:
    FileSave() = default;
    ~FileSave() { discard(); }
    FileSave(const FileSave &) = delete;
    FileSave &operator=(const FileSave &) = delete;

    // What a save does when a symbolic link in `path` leads elsewhere: in its
    // folders, or the file's own name. /tmp, /var and /etc, which macOS makes
    // links, are no such links, nor is a name that only differs in case or in
    // how its accents are written.
    enum class Links {
        Refuse,   // Not saved, and `problem` names the place it leads to. For a
                  // path an AI tool gives: the person allows a call by the path
                  // in it, so that must be where the file goes.
        Follow    // Saved where it leads. For a path the person chose.
    };

    // Whether `path`, which is absolute, is the place it says, as Links::Refuse has
    // it: not when a symbolic link leads it elsewhere, `problem` then naming where.
    // For a path an AI tool gives to be shown, read or sent, too.
    static bool check_links(const std::string &path, std::string &problem);

    // Whether a file could be saved at `path`, which is absolute: its folder is
    // there and can be written to, and nothing is there by that name, or, with
    // `replace`, a regular file that can be written to. Links::Refuse. Writes nothing.
    static bool check(const std::string &path, bool replace, std::string &problem);

    // What check() looks at, then the new file made. One over a file there gets that file's
    // permissions and attributes, and its owner and group where this user may
    // give them. A new one gets `mode`, less the umask.
    bool open(const std::string &path, bool replace, std::string &problem, Links links = Links::Refuse,
              mode_t mode = 0666);
    bool write(const void *data, size_t size, std::string &problem);
    // Ends the writing: all of it is on the disk.
    bool close(std::string &problem);
    // Moves it into place. A file that came there since open() is written over
    // only when open() had found one there to replace.
    bool commit(std::string &problem);
    // Gives it up: the new file is removed.
    void discard();

    // The file written to until commit(), and whether there is one to replace.
    const std::string &temporary() const { return m_temporary; }
    bool replaces() const { return m_replaces; }
    uint64_t size() const { return m_size; }

private:
    struct Place;
    static bool find(const std::string &path, bool replace, Links links, Place &place, std::string &problem);
    bool take_attributes(std::string &problem);

    int m_fd = -1;
    std::string m_target;      // where it goes, symbolic links followed
    std::string m_temporary;   // empty when there is none
    bool m_replaces = false;
    uint64_t m_size = 0;
};

#endif // CRT_FILE_SAVE_H
