/* This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at http://mozilla.org/MPL/2.0/. */

/* The few calls Kuchie needs from libarchive: walk an archive once, front to
 * back, and write chosen entries to files. */

#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#include "archive.h"
#include "archive_entry.h"

#define KA_EXPORT __attribute__((visibility("default"))) __attribute__((used))

/* Results of ka_open, ka_next and ka_write; lib/kuchie_archive.dart names
 * the same numbers. */
#define KA_END 0
#define KA_ENTRY 1
#define KA_DAMAGED (-1)
#define KA_LOCKED (-2)
#define KA_UNSUPPORTED (-3)
#define KA_TOO_LARGE (-4)
#define KA_DISK (-5)
#define KA_UNKNOWN_FORMAT (-6)

typedef struct {
  struct archive *archive;
  struct archive_entry *entry;
} ka_reader;

static int failure(ka_reader *reader) {
  const char *text = archive_error_string(reader->archive);
  if (archive_read_has_encrypted_entries(reader->archive) > 0) return KA_LOCKED;
  if (text == NULL) return KA_DAMAGED;
  if (strstr(text, "ncrypt") != NULL || strstr(text, "assphrase") != NULL)
    return KA_LOCKED;
  if (strstr(text, "Unrecognized archive format") != NULL)
    return KA_UNKNOWN_FORMAT;
  if (strstr(text, "unavailable") != NULL ||
      strstr(text, "nsupported") != NULL || strstr(text, "not supported") != NULL)
    return KA_UNSUPPORTED;
  return KA_DAMAGED;
}

KA_EXPORT ka_reader *ka_open(const char *path, int32_t *result) {
  ka_reader *reader = calloc(1, sizeof(ka_reader));
  if (reader == NULL) {
    *result = KA_DAMAGED;
    return NULL;
  }
  reader->archive = archive_read_new();
  archive_read_support_filter_none(reader->archive);
  archive_read_support_filter_gzip(reader->archive);
  archive_read_support_filter_xz(reader->archive);
  archive_read_support_format_zip(reader->archive);
  archive_read_support_format_rar(reader->archive);
  archive_read_support_format_rar5(reader->archive);
  archive_read_support_format_7zip(reader->archive);
  archive_read_support_format_tar(reader->archive);
  if (archive_read_open_filename(reader->archive, path, 64 * 1024) !=
      ARCHIVE_OK) {
    *result = failure(reader);
    archive_read_free(reader->archive);
    free(reader);
    return NULL;
  }
  *result = KA_ENTRY;
  return reader;
}

KA_EXPORT int32_t ka_next(ka_reader *reader) {
  int status;
  do {
    status = archive_read_next_header(reader->archive, &reader->entry);
  } while (status == ARCHIVE_RETRY);
  if (status == ARCHIVE_EOF) return KA_END;
  if (status == ARCHIVE_OK || status == ARCHIVE_WARN) return KA_ENTRY;
  return failure(reader);
}

/* The entry's name as its archive stores it, UTF-8 unless the archive is
 * older than that. Null when it has none. Valid until the next ka_next. */
KA_EXPORT const char *ka_name(ka_reader *reader) {
  const char *name = archive_entry_pathname(reader->entry);
  return name != NULL ? name : archive_entry_pathname_utf8(reader->entry);
}

/* Bytes, or -1 when the archive doesn't say. */
KA_EXPORT int64_t ka_size(ka_reader *reader) {
  return archive_entry_size_is_set(reader->entry)
             ? archive_entry_size(reader->entry)
             : -1;
}

/* 1 for a regular file; links and folders are 0. Some programs leave the
 * type out, and that is a file too. */
KA_EXPORT int32_t ka_is_file(ka_reader *reader) {
  mode_t type = archive_entry_filetype(reader->entry);
  return (type == AE_IFREG || type == 0) &&
         archive_entry_hardlink(reader->entry) == NULL &&
         archive_entry_symlink(reader->entry) == NULL;
}

KA_EXPORT int32_t ka_is_locked(ka_reader *reader) {
  return archive_entry_is_encrypted(reader->entry);
}

/* Writes the entry to [path], at most [limit] bytes. Returns its size, or
 * one of the results above; what was written then stays for the caller to
 * delete. */
KA_EXPORT int64_t ka_write(ka_reader *reader, const char *path, int64_t limit) {
  int file = open(path, O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC, 0644);
  if (file < 0) return KA_DISK;
  int64_t written = 0;
  int64_t result = 0;
  for (;;) {
    const void *block;
    size_t size;
    la_int64_t offset;
    int status = archive_read_data_block(reader->archive, &block, &size, &offset);
    if (status == ARCHIVE_EOF) break;
    if (status == ARCHIVE_RETRY) continue;
    if (status != ARCHIVE_OK) {
      result = failure(reader);
      break;
    }
    if (offset < 0 || offset > limit || (int64_t)size > limit - offset) {
      result = KA_TOO_LARGE;
      break;
    }
    const char *from = block;
    size_t left = size;
    off_t at = (off_t)offset;
    while (left > 0) {
      ssize_t count = pwrite(file, from, left, at);
      if (count < 0 && errno == EINTR) continue;
      if (count <= 0) {
        result = KA_DISK;
        break;
      }
      from += count;
      at += count;
      left -= (size_t)count;
    }
    if (result != 0) break;
    if (offset + (int64_t)size > written) written = offset + (int64_t)size;
  }
  if (close(file) != 0 && result == 0) result = KA_DISK;
  return result != 0 ? result : written;
}

KA_EXPORT void ka_close(ka_reader *reader) {
  if (reader == NULL) return;
  archive_read_free(reader->archive);
  free(reader);
}
