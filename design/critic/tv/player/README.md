# TV Player emulator evidence

Android TV emulator-5554, 1920×1080 at density 2. Font scale restored to 1.0. No app data cleared.

02–06: original native controls, pause, current subtitle and language selection. 16: paused Night of the Living Dead at 0:37. 19/20: actual bar/tracks at 1.3× text.

17/18 record the discovered Android Back double-dispatch bug, superseded by corrected installed-build captures24–29. 24: Languages;25: one Back to Language opener in tracks;26: another Back to Subtitles control;27: hidden Right seek0:30→0:40;28/29: dedicated media Play/Pause, clock advances to0:42. The final replay selected Häxan, not Night of the Living Dead.

08–13 were mislabeled navigation captures and removed. 14 is a title navigation capture;21 is the system launcher during installation,22 is the ready app; neither verifies playback.

Native clock and subtitle output work. Video remains black and logcat reports EGL_BAD_ATTRIBUTE; decoded video is not verified. Up Next/recovery/held acceleration are widget-tested rather than exercised on native playback. These captures are UI evidence, not video-rendering or performance acceptance.
