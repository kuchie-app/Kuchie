import 'package:hooks_riverpod/misc.dart';

import '../../category/controller/edit_category_controller.dart';
import 'library_manga_list.dart';

/// Asks the server's categories and library again, for a pull or the empty
/// category's Refresh. Categories made elsewhere (the web UI, another app)
/// show then; what is on screen stays until the answers come.
void reloadServerLibrary(void Function(ProviderOrFamily provider) invalidate) {
  invalidate(categoryControllerProvider);
  invalidate(libraryMangaListProvider);
}
