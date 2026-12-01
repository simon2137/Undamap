/**
 * Icons.ets - the lucide icons the web app uses, as 24x24 path commands.
 *
 * The port draws these with `Shape` + `Path` (see AppIcon in Ui.ets) instead
 * of shipping the SVGs: they are one-stroke outlines on a 24x24 grid, so the
 * path data is the whole icon, and a `Shape` scales it without resampling.
 *
 * Geometry is copied from the version the web app pins, **lucide-react
 * 1.63.0** (see reference/upstream/package-lock.json). Several of these marks
 * were redrawn between the 0.5xx series and 1.63 — moon, book-open, sparkles,
 * pencil, copy, flask-conical — so do not paste a path from an older release
 * or from lucide.dev without checking it against the pinned version.
 *
 * Where the web app uses one of these only as a hover affordance that a
 * touch screen has no use for, the constant is kept so the shapes stay in one
 * place.
 */

/** lucide's Moon — "switch to dark". */
export const MOON: string = 'M20.985 12.486a9 9 0 1 1-9.473-9.472c.405-.022.617.46.402.803'
  + 'a6 6 0 0 0 8.268 8.268c.344-.215.825-.004.803.401';

/** lucide's Sun — "switch to light". */
export const SUN: string = 'M12 8a4 4 0 1 0 0 8 4 4 0 0 0 0-8Z M12 2v2 M12 20v2 '
  + 'M4.93 4.93l1.41 1.41 M17.66 17.66l1.41 1.41 M2 12h2 M20 12h2 '
  + 'M6.34 17.66l-1.41 1.41 M19.07 4.93l-1.41 1.41';

/** lucide's Download: the tray, the arrow and the shaft. */
export const DOWNLOAD: string = 'M12 15V3 M21 15v4a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2v-4 '
  + 'M7 10l5 5 5-5';

/** lucide's Upload: the same tray, the arrow pointing up. */
export const UPLOAD: string = 'M12 3v12 M21 15v4a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2v-4 '
  + 'M17 8l-5-5-5 5';

/**
 * lucide's ImagePlus: "Upload an image" in the floor plan picker.
 *
 * The frame, the "+" and the mountain; the circle is the sun of the picture.
 * The sun was missing here, which left the frame looking like an empty box.
 */
export const IMAGE_PLUS: string = 'M16 5h6 M19 2v6 M21 11.5V19a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2'
  + 'V5a2 2 0 0 1 2-2h7.5 M21 15l-3.086-3.086a2 2 0 0 0-2.828 0L6 21 '
  + 'M9 11a2 2 0 1 1 0-4 2 2 0 0 1 0 4Z';

/** lucide's Copy: the back sheet and the front sheet. */
export const COPY: string = 'M4 16c-1.1 0-2-.9-2-2V4c0-1.1.9-2 2-2h10c1.1 0 2 .9 2 2 '
  + 'M10 8h10a2 2 0 0 1 2 2v10a2 2 0 0 1-2 2H10a2 2 0 0 1-2-2V10a2 2 0 0 1 2-2z';

/** lucide's RotateCcw: "reset to default" (counter-clockwise, as the web app). */
export const ROTATE_CCW: string = 'M3 12a9 9 0 1 0 9-9 9.75 9.75 0 0 0-6.74 2.74L3 8 '
  + 'M3 3v5h5';

/** lucide's Plus. */
export const PLUS: string = 'M5 12h14 M12 5v14';

/**
 * lucide's ZoomIn: the lens, the handle and the plus.
 *
 * The plus of 1.63.0 is short and sits in the middle of the lens: the vertical
 * stroke runs y=8..14 and the bar x=8..14, both centred on (11,11) — the lens
 * centre, not the 24-grid centre. Drawing it from edge to edge (the obvious
 * "M5 12h14 M12 5v14") is what makes the mark look hand-drawn and crooked.
 */
export const ZOOM_IN: string = 'M11 8v6 M8 11h6 '
  + 'M19 11a8 8 0 1 1-16 0 8 8 0 0 1 16 0Z M21 21l-4.35-4.35';

/** lucide's ZoomOut: the same, with the plus' bar only. */
export const ZOOM_OUT: string = 'M8 11h6 '
  + 'M19 11a8 8 0 1 1-16 0 8 8 0 0 1 16 0Z M21 21l-4.35-4.35';

/** lucide's Maximize: the four corners, "fit to view". */
export const MAXIMIZE: string = 'M8 3H5a2 2 0 0 0-2 2v3 M16 3h3a2 2 0 0 1 2 2v3 '
  + 'M8 21H5a2 2 0 0 1-2-2v-3 M16 21h3a2 2 0 0 0 2-2v-3';

/** lucide's Maximize2: the two opposed corners, "enlarge". */
export const MAXIMIZE_2: string = 'M15 3h6v6 M9 21H3v-6 M21 3l-7 7 M3 21l7-7';

/** lucide's Columns3: the frame and the two dividers. */
export const COLUMNS_3: string = 'M5 3h14a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2'
  + 'V5a2 2 0 0 1 2-2z M9 3v18 M15 3v18';

/** lucide's Pencil. */
export const PENCIL: string = 'M21.174 6.812a1 1 0 0 0-3.986-3.987L3.842 16.174'
  + 'a2 2 0 0 0-.5.83l-1.321 4.352a.5.5 0 0 0 .623.622l4.353-1.32'
  + 'a2 2 0 0 0 .83-.497z M15 5l4 4';

/** lucide's ChevronUp / ChevronDown / ChevronsUpDown: the sort markers. */
export const CHEVRON_UP: string = 'm6 15 6-6 6 6';
export const CHEVRON_DOWN: string = 'm6 9 6 6 6-6';
export const CHEVRONS_UP_DOWN: string = 'm7 15 5 5 5-5 M7 9l5-5 5 5';

/** lucide's Bug, "Report a problem". */
export const BUG: string = 'M8 2l1.88 1.88 M14.12 3.88L16 2 M9 7.13v-1a3.003 3.003 0 1 1 6 0v1 '
  + 'M12 20c-3.3 0-6-2.7-6-6v-3a4 4 0 0 1 4-4h4a4 4 0 0 1 4 4v3c0 3.3-2.7 6-6 6 '
  + 'M12 20v-9 M6.53 9C4.6 8.8 3 7.1 3 5 M6 13H2 M3 21c0-2.1 1.7-3.9 3.8-4 '
  + 'M20.97 5c0 2.1-1.6 3.8-3.5 4 M22 13h-4 M17.2 17c2.1.1 3.8 1.9 3.8 4';

/** lucide's BookOpen, "Docs". */
export const BOOK_OPEN: string = 'M12 5v16 '
  + 'M20.001 19A2 2 0 0 0 22 17V5a2 2 0 0 0-1.999-2L16 3.002A5 5 0 0 0 12 5'
  + 'a5 5 0 0 0-4-2H4a2 2 0 0 0-2 2v12a2 2 0 0 0 1.999 2H8a5 5 0 0 1 4 2'
  + ' 5 5 0 0 1 4-2z';

/**
 * lucide's Sparkles, "What's new".
 *
 * The big four-point star, the small "+" at its top right, and the small dot
 * at its bottom left. The dot was missing here, so the mark read as a lone
 * star rather than the constellation the web app shows.
 */
export const SPARKLES: string = 'M11.017 2.814a1 1 0 0 1 1.966 0l1.051 5.558a2 2 0 0 0 '
  + '1.594 1.594l5.558 1.051a1 1 0 0 1 0 1.966l-5.558 1.051a2 2 0 0 0-1.594 1.594'
  + 'l-1.051 5.558a1 1 0 0 1-1.966 0l-1.051-5.558a2 2 0 0 0-1.594-1.594'
  + 'l-5.558-1.051a1 1 0 0 1 0-1.966l5.558-1.051a2 2 0 0 0 1.594-1.594z '
  + 'M20 2v4 M22 4h-4 M4 22a2 2 0 1 1 0-4 2 2 0 0 1 0 4Z';

/** lucide's CircleHelp: the help button in the bottom corner. */
export const CIRCLE_HELP: string = 'M12 22a10 10 0 1 1 0-20 10 10 0 0 1 0 20Z '
  + 'M9.09 9a3 3 0 0 1 5.83 1c0 2-3 3-3 3 M12 17h.01';

/** lucide's Info: a plain "i" in a ring, the help dots of the settings rows. */
export const INFO_CIRCLE: string = 'M12 22a10 10 0 1 1 0-20 10 10 0 0 1 0 20Z '
  + 'M12 16v-4 M12 8h.01';

/** lucide's CircleAlert: an error, a red ring with an exclamation. */
export const CIRCLE_ALERT: string = 'M12 22a10 10 0 1 1 0-20 10 10 0 0 1 0 20Z '
  + 'M12 8v4 M12 16h.01';

/** lucide's TriangleAlert: a warning, the filled-corner triangle. */
export const TRIANGLE_ALERT: string = 'm21.73 18-8-14a2 2 0 0 0-3.48 0l-8 14'
  + 'A2 2 0 0 0 4 21h16a2 2 0 0 0 1.73-3 M12 9v4 M12 17h.01';

/** lucide's Check. */
export const CHECK: string = 'M20 6 9 17l-5-5';

/**
 * lucide's Pipette: the eyedropper of the browser's colour picker.
 *
 * 1.63.0 draws the dropper as three strokes: a long diagonal shaft from the
 * tip, a small tail at the tip's corner, and the collar + rubber bulb as one
 * closed outline with 1-unit arcs. What was here before was the older
 * drawing (two separate diagonal bars plus a 2.1-unit collar), which sits a
 * little differently on the 24 grid, so it was replaced rather than patched.
 */
export const PIPETTE: string = 'm12 9-8.414 8.414A2 2 0 0 0 3 18.828v1.344'
  + 'a2 2 0 0 1-.586 1.414A2 2 0 0 1 3.828 21h1.344'
  + 'a2 2 0 0 0 1.414-.586L15 12 '
  + 'M18 9 18.4 9.4a1 1 0 1 1-3 3l-3.8-3.8a1 1 0 1 1 3-3l.4.4 3.4-3.4'
  + 'a1 1 0 1 1 3 3z '
  + 'M2 22 2.414 21.586';

/** lucide's X. */
export const X: string = 'M18 6 6 18 M6 6l12 12';

/** lucide's Trash2: the lid, the can and the two strokes. */
export const TRASH_2: string = 'M10 11v6 M14 11v6 M19 6v14a2 2 0 0 1-2 2H7a2 2 0 0 1-2-2V6 '
  + 'M3 6h18 M8 6V4a2 2 0 0 1 2-2h4a2 2 0 0 1 2 2v2';

/** lucide's Cable: a cable with two plugs (the "advice" state of the checklist). */
export const CABLE: string = 'M17 19a1 1 0 0 1-1-1v-2a2 2 0 0 1 2-2h2a2 2 0 0 1 2 2v2a1 1 0 0 1-1 1z '
  + 'M17 21v-2 M19 14V6.5a1 1 0 0 0-7 0v11a1 1 0 0 1-7 0V10 M21 21v-2 M3 5V3 '
  + 'M4 10a2 2 0 0 1-2-2V6a1 1 0 0 1 1-1h4a1 1 0 0 1 1 1v2a2 2 0 0 1-2 2z M7 5V3';

/** lucide's PlugZap, "Test connection". */
export const PLUG_ZAP: string = 'M6.3 20.3a2.4 2.4 0 0 0 3.4 0L12 18l-6-6-2.3 2.3'
  + 'a2.4 2.4 0 0 0 0 3.4Z M2 22l3-3 M7.5 13.5L10 11 M10.5 16.5L13 14 M18 3l-4 4h6l-4 4';

/**
 * lucide's Settings2 — the "Speed test settings" row of the measuring menu.
 *
 * Upstream draws this one as a circle element as well as paths, so the two
 * knobs are real circles rather than a hand-written approximation:
 * `M14 17H5`, `M19 7h-9`, circle(17,17,r3), circle(7,7,r3).
 * AppIcon only takes path commands, so each circle is emitted as two arcs.
 */
export const SETTINGS_2: string = 'M14 17H5 M19 7h-9 '
  + 'M20 17a3 3 0 1 1-6 0 3 3 0 0 1 6 0Z '
  + 'M10 7a3 3 0 1 1-6 0 3 3 0 0 1 6 0Z';

/** lucide's LoaderCircle: the spinner of "Test connection" while it runs. */
export const LOADER_CIRCLE: string = 'M21 12a9 9 0 1 1-6.219-8.56';

/** lucide's ExternalLink, "Open GitHub issue". */
export const EXTERNAL_LINK: string = 'M15 3h6v6 M10 14 21 3 M18 13v6a2 2 0 0 1-2 2H5'
  + 'a2 2 0 0 1-2-2V8a2 2 0 0 1 2-2h6';

/**
 * lucide's Router, an access point on the plan.
 *
 * 1.63.0's router is a wide flat body along the bottom with two LED dots, a
 * short antenna stub and two wifi arcs above it. What was here before was the
 * older drawing — a tall box on legs — which is a different picture entirely,
 * so this one had to be replaced rather than patched.
 */
export const ROUTER: string = 'M4 14L20 14A2 2 0 0 1 22 16L22 20A2 2 0 0 1 20 22'
  + 'L4 22A2 2 0 0 1 2 20L2 16A2 2 0 0 1 4 14Z '
  + 'M6.01 18H6 M10.01 18H10 M15 10v4 '
  + 'M17.84 7.17a4 4 0 0 0-5.66 0 M20.66 4.34a8 8 0 0 0-11.31 0';

/**
 * The other two marker icons, verbatim from lucide 1.63.0 as the web app's
 * ACCESS_POINT_ICONS carries them (read out of the shipped 1.0.0 bundle):
 * "wifi" for a mesh node, "radio-tower" for an outdoor access point. The
 * picker shows the same three drawings it does.
 */
export const WIFI: string = 'M12 20h.01 M2 8.82a15 15 0 0 1 20 0 '
  + 'M5 12.859a10 10 0 0 1 14 0 M8.5 16.429a5 5 0 0 1 7 0';

export const RADIO_TOWER: string = 'M4.9 16.1C1 12.2 1 5.8 4.9 1.9 '
  + 'M7.8 4.7a6.14 6.14 0 0 0-.8 7.5 M10 9a2 2 0 1 0 4 0a2 2 0 1 0-4 0 '
  + 'M16.2 4.8c2 2 2.26 5.11.8 7.47 M19.1 1.9a9.96 9.96 0 0 1 0 14.1 '
  + 'M9.5 18h5 m8 22 4-11 4 11';

/** lucide's FlaskConical, "Add sample points" (mock mode). */
export const FLASK_CONICAL: string = 'M14 2v6a2 2 0 0 0 .245.96l5.51 10.08A2 2 0 0 1 18 22H6'
  + 'a2 2 0 0 1-1.755-2.96l5.51-10.08A2 2 0 0 0 10 8V2 M6.453 15h11.094 M8.5 2h7';

/** lucide's MousePointerClick / Footprints / ChartArea: the three next-step hints. */
export const MOUSE_POINTER_CLICK: string = 'M14 4.1 12 6 M5.1 8l-2.9-.8 M6 12l-1.9 2 '
  + 'M7.2 2.2 8 5.1 M9.037 9.69a.498.498 0 0 1 .653-.653l11 4.5a.5.5 0 0 1-.074.949'
  + 'l-4.349 1.041a1 1 0 0 0-.74.739l-1.04 4.35a.5.5 0 0 1-.95.074z';

export const FOOTPRINTS: string = 'M4 16v-2.38C4 11.5 2.97 10.5 3 8c.03-2.72 1.49-6 4.5-6'
  + 'C9.37 2 10 3.8 10 5.5c0 3.11-2 5.66-2 8.68V16a2 2 0 1 1-4 0Z '
  + 'M20 20v-2.38c0-2.12 1.03-3.12 1-5.62-.03-2.72-1.49-6-4.5-6C14.63 6 14 7.8 14 9.5'
  + 'c0 3.11 2 5.66 2 8.68V20a2 2 0 1 0 4 0Z M16 17h4 M4 13h4';

export const CHART_AREA: string = 'M3 3v16a2 2 0 0 0 2 2h16 '
  + 'M7 11.207a.5.5 0 0 1 .146-.353l2-2a.5.5 0 0 1 .708 0l3.292 3.292'
  + 'a.5.5 0 0 0 .708 0l4.292-4.292a.5.5 0 0 1 .854.353V16a1 1 0 0 1-1 1H8a1 1 0 0 1-1-1z';

/**
 * The GitHub mark of the header. lucide has no "Github" in 1.63, and the web
 * app carries its own component (src/components/layout/GithubIcon.tsx), so
 * this is that path pair, verbatim.
 */
export const GITHUB: string = 'M15 22v-4a4.8 4.8 0 0 0-1-3.5c3 0 6-2 6-5.5'
  + '.08-1.25-.27-2.48-1-3.5.28-1.15.28-2.35 0-3.5 0 0-1 0-3 1.5'
  + '-2.64-.5-5.36-.5-8 0C6 2 5 2 5 2c-.3 1.15-.3 2.35 0 3.5A5.403 5.403 0 0 0 4 9'
  + 'c0 3.5 3 5.5 6 5.5-.39.49-.68 1.05-.85 1.65-.17.6-.22 1.23-.15 1.85v4 '
  + 'M9 18c-4.51 2-5-2-7-2';
