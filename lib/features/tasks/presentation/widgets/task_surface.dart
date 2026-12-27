import 'package:flutter/material.dart';

/// The clipped upper corner repeats the silhouette of the home action without
/// reusing its animation controller or introducing a blur layer on every row.
const taskControlShape = BeveledRectangleBorder(
  borderRadius: BorderRadius.only(topRight: Radius.circular(9)),
);
