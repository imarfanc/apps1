// Hand-drawn stand-ins for the SF Symbols the layouts and the panel use. A browser cannot draw
// SF Symbols, so these are simple look-alikes, not Apple's artwork. A symbol missing here falls back to
// the key's text label, which is what the app does when a symbol cannot load. Add one when a layout
// starts using a new symbol.

// SF Symbols fill their image edge to edge, so the look-alikes are cropped to the drawing.
const VIEW = `viewBox="2 2 20 20" width="20" height="20"`;
const stroke = (paths, width = 1.9) => `<svg xmlns="http://www.w3.org/2000/svg" ${VIEW} fill="none" stroke="currentColor" stroke-width="${width}" stroke-linecap="round" stroke-linejoin="round">${paths}</svg>`;
const fill = (paths) => `<svg xmlns="http://www.w3.org/2000/svg" ${VIEW} fill="currentColor">${paths}</svg>`;
const circleArrow = (forward, number) => stroke(
  (forward ? `<path d="M12 4.5a7.5 7.5 0 1 1-7.1 5.1"/><path d="M12 1.8l3 2.7-3 2.7" fill="currentColor"/>`
    : `<path d="M12 4.5a7.5 7.5 0 1 0 7.1 5.1"/><path d="M12 1.8l-3 2.7 3 2.7" fill="currentColor"/>`)
  + `<text x="12" y="15.6" font-family="-apple-system,system-ui,sans-serif" font-size="${number.length > 1 ? 7.5 : 9}" font-weight="600" text-anchor="middle" fill="currentColor" stroke="none">${number}</text>`, 1.6);
const square = (inner) => stroke(`<rect x="3.5" y="3.5" width="17" height="17" rx="4"/>${inner}`, 1.7);

export const SYMBOLS = {
  "xmark": stroke(`<path d="M6 6l12 12M18 6L6 18"/>`, 2.4),
  "ellipsis.circle": stroke(`<circle cx="12" cy="12" r="9"/><circle cx="8" cy="12" r=".6" fill="currentColor"/><circle cx="12" cy="12" r=".6" fill="currentColor"/><circle cx="16" cy="12" r=".6" fill="currentColor"/>`, 1.7),
  "keyboard": stroke(`<rect x="2.5" y="6" width="19" height="12" rx="2"/><path d="M6 9.5h.01M9 9.5h.01M12 9.5h.01M15 9.5h.01M18 9.5h.01M6 12.5h.01M9 12.5h.01M12 12.5h.01M15 12.5h.01M18 12.5h.01M8 15.5h8"/>`, 1.6),
  "clipboard": stroke(`<rect x="5" y="4.5" width="14" height="17" rx="2.5"/><rect x="9" y="2.5" width="6" height="4" rx="1.2"/>`, 1.7),
  "magnifyingglass": stroke(`<circle cx="10.5" cy="10.5" r="6.5"/><path d="M15.5 15.5L21 21"/>`, 2.1),
  "chevron.backward": stroke(`<path d="M15 4L7 12l8 8"/>`, 2.4),
  "chevron.forward": stroke(`<path d="M9 4l8 8-8 8"/>`, 2.4),
  "playpause.fill": fill(`<path d="M2 5.5v13l9-6.5z"/><rect x="13" y="6" width="3.2" height="12" rx="1"/><rect x="18.2" y="6" width="3.2" height="12" rx="1"/>`),
  "backward.end.fill": fill(`<rect x="4" y="5" width="3.2" height="14" rx="1"/><path d="M20 5v14L8.5 12z"/>`),
  "forward.end.fill": fill(`<rect x="16.8" y="5" width="3.2" height="14" rx="1"/><path d="M4 5v14l11.5-7z"/>`),
  "backward.frame.fill": fill(`<path d="M13 5v14L3 12z"/><rect x="15.5" y="5" width="3.6" height="14" rx="1"/>`),
  "forward.frame.fill": fill(`<path d="M11 5v14l10-7z"/><rect x="4.9" y="5" width="3.6" height="14" rx="1"/>`),
  "gobackward.10": circleArrow(false, "10"),
  "gobackward.5": circleArrow(false, "5"),
  "goforward.10": circleArrow(true, "10"),
  "goforward.5": circleArrow(true, "5"),
  "tortoise.fill": fill(`<path d="M3 15c0-4 3.5-7 8-7s8 3 8 6.5c1.2-.3 2.2.4 2.5 1.2.2.6-.3 1.3-1.5 1.3H18l1 2.2h-2.4l-1.2-2.2H8.4L7.2 19.2H4.8l1.1-2.4C4 16.5 3 15.9 3 15z"/>`),
  "hare.fill": fill(`<path d="M4 15.5c0-3 3-5.2 7-5.2 1.8 0 3.3.4 4.4 1.1l1.6-5.2c.2-.8 1.4-.7 1.4.2l-.6 5.6c1.6.4 3 1.5 3.2 3.2.1.7-.4 1.3-1.1 1.3H18l.8 2.3h-2.3l-1-2.3H9.2l-1.5 2.3H5.2l1.7-2.6C5.1 16.6 4 16.2 4 15.5z"/><path d="M14.8 10.4l-1.2-5c-.2-.8.9-1.2 1.3-.5l2 4.7z"/>`),
  "speaker.wave.1.fill": fill(`<path d="M3 9h4l5-4.5v15L7 15H3z"/><path d="M15 9.2a4 4 0 0 1 0 5.6" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round"/>`),
  "speaker.wave.3.fill": fill(`<path d="M2 9h4l5-4.5v15L6 15H2z"/><g fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round"><path d="M14 9.5a3.4 3.4 0 0 1 0 5"/><path d="M16.6 7.3a6.6 6.6 0 0 1 0 9.4"/><path d="M19.2 5.1a9.8 9.8 0 0 1 0 13.8"/></g>`),
  "speaker.slash.fill": fill(`<path d="M4 9h4l5-4.5v15L8 15H4z"/><path d="M3 3l18 18" stroke="currentColor" stroke-width="2" stroke-linecap="round"/>`),
  "captions.bubble": stroke(`<path d="M5 4h14a2.5 2.5 0 0 1 2.5 2.5v8A2.5 2.5 0 0 1 19 17h-8l-4.5 3.5V17H5a2.5 2.5 0 0 1-2.5-2.5v-8A2.5 2.5 0 0 1 5 4z"/><path d="M7 9.5h3.5M12.5 9.5H17M7 12.5h5M14 12.5h3"/>`, 1.6),
  "rectangle.ratio.16.to.9": stroke(`<rect x="2.5" y="7" width="19" height="10.5" rx="2.5"/>`, 1.9),
  "pip": stroke(`<rect x="2.5" y="4.5" width="15" height="11" rx="2.2"/><rect x="11" y="10.5" width="10.5" height="8" rx="1.8" fill="currentColor" fill-opacity=".001"/>`, 1.7),
  "arrow.up.left.and.arrow.down.right": stroke(`<path d="M4 10V4h6M4 4l6.5 6.5M20 14v6h-6M20 20l-6.5-6.5"/>`, 1.9),
  "arrow.up.left.and.arrow.down.right.square": square(`<path d="M8 11.5V8h3.5M8 8l3.2 3.2M16 12.5V16h-3.5M16 16l-3.2-3.2"/>`),
  "arrow.uturn.backward.square": square(`<path d="M10 8.5L7.5 11l2.5 2.5M7.5 11H14a2.5 2.5 0 0 1 0 5h-2"/>`),
  "plus.square.on.square": stroke(`<rect x="7.5" y="7.5" width="13" height="13" rx="3"/><path d="M4 15.5V6.5a2.5 2.5 0 0 1 2.5-2.5h9M14 11v6M11 14h6"/>`, 1.7),
  "xmark.square": square(`<path d="M9 9l6 6M15 9l-6 6"/>`),
  "minus.square": square(`<path d="M8 12h8"/>`),
  "camera.viewfinder": stroke(`<path d="M3 8V5.5A2.5 2.5 0 0 1 5.5 3H8M16 3h2.5A2.5 2.5 0 0 1 21 5.5V8M21 16v2.5a2.5 2.5 0 0 1-2.5 2.5H16M8 21H5.5A2.5 2.5 0 0 1 3 18.5V16"/><path d="M7.5 9.5h2l1-1.5h3l1 1.5h2v6.5h-9z"/><circle cx="12" cy="12.6" r="1.7"/>`, 1.5),
  "questionmark.circle": stroke(`<circle cx="12" cy="12" r="9"/><path d="M9.5 9.5a2.5 2.5 0 1 1 3.4 2.3c-.6.3-.9.8-.9 1.4v.6"/><path d="M12 16.8h.01"/>`, 1.8),
  "apple.logo": fill(`<path d="M16.4 12.6c0-2.3 1.9-3.4 2-3.5-1.1-1.6-2.8-1.8-3.4-1.8-1.4-.1-2.8.9-3.5.9s-1.8-.8-3-.8C6.9 7.4 5.5 8.3 4.7 9.7c-1.6 2.8-.4 6.9 1.1 9.2.8 1.1 1.7 2.3 2.9 2.3 1.2-.1 1.6-.7 3-.7s1.8.7 3 .7c1.3 0 2-1.1 2.8-2.3.9-1.3 1.2-2.5 1.3-2.6-.1 0-2.4-.9-2.4-3.7zM14.1 5.8c.6-.8 1.1-1.8 1-2.9-.9 0-2.1.6-2.7 1.4-.6.7-1.1 1.8-1 2.8 1 .1 2-.5 2.7-1.3z"/>`),
  "sparkle": fill(`<path d="M12 2.5c.6 4.9 2.6 6.9 7.5 7.5-4.9.6-6.9 2.6-7.5 7.5-.6-4.9-2.6-6.9-7.5-7.5 4.9-.6 6.9-2.6 7.5-7.5z" transform="translate(0 2)"/>`),
  "checklist": stroke(`<path d="M3.5 6.5l1.5 1.5 3-3M3.5 14.5l1.5 1.5 3-3"/><path d="M11 6.5h9.5M11 15h9.5"/>`, 1.8),
  "hexagon": stroke(`<path d="M12 2.8l8 4.6v9.2l-8 4.6-8-4.6V7.4z"/>`, 1.8),
  "clock": stroke(`<circle cx="12" cy="12" r="9"/><path d="M12 7v5l3 2"/>`, 1.8),
  "checkmark.circle.fill": fill(`<path d="M12 3a9 9 0 1 0 0 18 9 9 0 0 0 0-18zm-1.2 13.2l-4-4 1.4-1.4 2.6 2.6 5.2-5.2 1.4 1.4z"/>`),
  "xmark.circle.fill": fill(`<path d="M12 3a9 9 0 1 0 0 18 9 9 0 0 0 0-18zm3.5 11.1l-1.4 1.4L12 13.4l-2.1 2.1-1.4-1.4 2.1-2.1-2.1-2.1 1.4-1.4 2.1 2.1 2.1-2.1 1.4 1.4-2.1 2.1z"/>`),
  "key.fill": fill(`<path d="M8 6.5a5.5 5.5 0 0 1 5.3 7H21v3h-2v2.5h-3V16.5h-2.7A5.5 5.5 0 1 1 8 6.5zm-1 4a1.5 1.5 0 1 0 0 3 1.5 1.5 0 0 0 0-3z"/>`),
  "chevron.up.chevron.down": stroke(`<path d="M8 9.5l4-4 4 4M8 14.5l4 4 4-4"/>`, 2),
};

// The two icons SystemMuteButton draws (Material Symbols volume-up and volume-off), copied from Sources/SystemVolume.swift.
export const SOUND_ON = `<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24"><path fill="currentColor" d="M14 20.725v-2.05q2.25-.65 3.625-2.5t1.375-4.2t-1.375-4.2T14 5.275v-2.05q3.1.7 5.05 3.138T21 11.975t-1.95 5.613T14 20.725M3 15V9h4l5-5v16l-5-5zm11 1V7.95q1.175.55 1.838 1.65T16.5 12q0 1.275-.663 2.363T14 16"/></svg>`;
export const SOUND_OFF = `<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24"><path fill="currentColor" d="m19.8 22.6l-3.025-3.025q-.625.4-1.325.688t-1.45.462v-2.05q.35-.125.688-.25t.637-.3L12 14.8V20l-5-5H3V9h3.2L1.4 4.2l1.4-1.4l18.4 18.4zm-.2-5.8l-1.45-1.45q.425-.775.638-1.625t.212-1.75q0-2.35-1.375-4.2T14 5.275v-2.05q3.1.7 5.05 3.138T21 11.975q0 1.325-.363 2.55T19.6 16.8m-3.35-3.35L14 11.2V7.95q1.175.55 1.838 1.65T16.5 12q0 .375-.062.738t-.188.712M12 9.2L9.4 6.6L12 4z"/></svg>`;
// Material Symbols speed, from Sources/YouTubeSpeed.swift.
export const SPEED = `<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24"><path fill="currentColor" d="M10.45 15.5q.625.625 1.575.588T13.4 15.4l4.225-6.325q.225-.35-.062-.638t-.638-.062L10.6 12.6q-.65.45-.712 1.363t.562 1.537M5.1 20q-.55 0-1.012-.238t-.738-.712q-.65-1.175-1-2.437T2 14q0-2.075.788-3.9t2.137-3.175T8.1 4.788T12 4q2.05 0 3.85.775T19 6.888t2.15 3.125t.825 3.837q.025 1.375-.312 2.688t-1.038 2.512q-.275.475-.737.713T18.874 20z"/></svg>`;

export const svgURL = (svg) => "data:image/svg+xml;charset=utf-8," + encodeURIComponent(svg);
