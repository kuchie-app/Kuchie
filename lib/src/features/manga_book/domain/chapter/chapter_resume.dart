// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

/// The zero-based page a chapter opens at and shows as its progress, or null
/// to start from the beginning with no page shown.
///
/// An unread chapter resumes at any saved page. A read chapter keeps its
/// look but resumes part-way through a re-read; finished again (the last
/// page) or never re-opened (page 0), it starts over.
int? chapterResumePage({
  required bool isRead,
  required int lastPageRead,
  required int pageCount,
}) {
  if (lastPageRead <= 0) return null;
  if (isRead && pageCount > 0 && lastPageRead >= pageCount - 1) return null;
  return lastPageRead;
}
