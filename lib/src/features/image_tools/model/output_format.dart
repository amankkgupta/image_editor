enum OutputFormat {
  png('PNG', 'png'),
  jpeg('JPG', 'jpg'),
  pdf('PDF', 'pdf'),
  gif('GIF', 'gif'),
  ;

  const OutputFormat(this.label, this.extension);

  final String label;
  final String extension;
}
