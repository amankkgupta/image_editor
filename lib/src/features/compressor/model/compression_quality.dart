class CompressionQuality {
  const CompressionQuality({
    required this.averageSsim,
    required this.passingBlockFraction,
    required this.meanRgbError,
  });

  final double averageSsim;
  final double passingBlockFraction;
  final double meanRgbError;

  bool get passes =>
      averageSsim >= 0.98 && passingBlockFraction >= 0.95 && meanRgbError <= 4;
}
