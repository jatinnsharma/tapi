package com.example.real_world_exploration

import androidx.core.content.FileProvider

/** Its own class, so it never clashes with a plugin's FileProvider entry. */
class DayShareFileProvider : FileProvider()
