const passportPhotoWidth = 630;
const passportPhotoHeight = 810;

enum CropPreset {
  free('Free', null),
  square('1:1', 1),
  circle('Circle', 1),
  passport('Passport', passportPhotoWidth / passportPhotoHeight),
  landscape('4:3', 4.0 / 3.0),
  portrait('3:4', 3.0 / 4.0),
  widescreen('16:9', 16.0 / 9.0);

  const CropPreset(this.label, [this.aspectRatio]);

  final String label;
  final double? aspectRatio;

  bool get isCircular => this == CropPreset.circle;
}
