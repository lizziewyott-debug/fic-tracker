/// The words shown for a review category, translated for the built-in three.
library;

import '../../core/i18n/strings.dart';
import '../../core/reviews/work_review.dart';

String reviewCategoryLabel(ReviewCategory category) {
  switch (category.id) {
    case 'plot':
      return tr('screen.reviews.reviews.screen.category_plot');
    case 'characters':
      return tr('screen.reviews.reviews.screen.category_characters');
    case 'prose':
      return tr('screen.reviews.reviews.screen.category_prose');
    default:
      return category.name;
  }
}
