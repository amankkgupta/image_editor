const maxOutputEdge = 10000;
const maxOutputPixels = 25000000;

/// Limit explicitly requested output sizes to avoid unbounded allocations.
bool isValidOutputSize(int? width, int? height) {
  return width != null &&
      height != null &&
      width > 0 &&
      height > 0 &&
      width <= maxOutputEdge &&
      height <= maxOutputEdge &&
      width * height <= maxOutputPixels;
}

const outputSizeHelp =
    'Enter positive dimensions up to 10,000 px and 25 megapixels.';
