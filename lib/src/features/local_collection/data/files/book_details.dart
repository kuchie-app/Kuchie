// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

/// What a file says about itself; everything it leaves out is null.
class BookDetails {
  const BookDetails({
    this.series,
    this.title,
    this.author,
    this.artist,
    this.description,
    this.rightToLeft,
  });

  /// The series a comic belongs to; files that share one become its chapters.
  final String? series;
  final String? title;
  final String? author;
  final String? artist;
  final String? description;

  /// Which way a comic's pages turn.
  final bool? rightToLeft;
}
