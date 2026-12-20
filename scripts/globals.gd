# Autoloaded shared state reachable from any script.
extends Node

var passages := PackedStringArray()
var state := ConfigFile.new()
var config := BookConfig.new()
var chapter_starts := PackedInt32Array()
var image_pages: Dictionary[int, Array] = {}
var ruby_pages: Dictionary[int, Array] = {}
var position_index := 0
var image_index := -1
var chapter_titles := PackedStringArray()
var contents_starts := PackedInt32Array()
var contents_ends := PackedInt32Array()
var chapter_end := 0
var reading := false
var voiced := false
