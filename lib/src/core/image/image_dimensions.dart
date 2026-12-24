/// Limit explicitly requested output sizes to avoid unbounded allocations.
bool isValidOutputSize(int? width, int? height) {
  return width != null &&
      height != null &&
      width > 0 &&
      height > 0 &&
      width <= 10000 &&
      height <= 10000 &&
      width * height <= 25000000;
}

const outputSizeHelp =
    'Enter positive dimensions up to 10,000 px and 25 megapixels.';
