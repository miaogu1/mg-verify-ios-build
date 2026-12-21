import 'package:flutter/material.dart';

// The API uses 0 for 16 characters and 1 for 32 characters.
const agentCardLengthOptions = [
  DropdownMenuItem(value: 0, child: Text('16 位')),
  DropdownMenuItem(value: 1, child: Text('32 位')),
];
