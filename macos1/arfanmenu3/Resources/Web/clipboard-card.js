// One Clipboard History item drawn as a card: a coloured header band with the
// kind, how long ago and the app's icon, a preview of what was copied, and a
// details line. Used by the Clipboard History panel (clipboard.html) and the
// Settings window's live preview, so it depends on nothing but bridge.js's
// optional `menu3.appIcon`, and only draws; selection and keys are the
// caller's.
//
//   window.clipboardCard(item, look, index) → HTMLElement
//
// `look` is the Options' `look` (size, header, radius, lines, showIcon,
// iconStyle, showTime, showDetails, showNumbers). `index` is the item's place in the list:
// the first nine show ⌘1–⌘9.

(function () {
  "use strict";

  /** Card sizes in px. Side layouts use the full width and 0.72 × the height. */
  const SIZES = { s: [180, 180], m: [220, 230], l: [270, 290] };

  const KINDS = {
    text: { name: "Text", color: "#8e8e93" },
    code: { name: "Code", color: "#30a14e" },
    link: { name: "Link", color: "#5b7cfa" },
    image: { name: "Image", color: "#f2683c" },
    file: { name: "File", color: "#1f9bb5" },
    color: { name: "Colour", color: "#a550d8" },
  };

  /** Header colours for "app": a bundle ID always lands on the same one. */
  const PALETTE = ["#1e88e5", "#34a853", "#e3a008", "#5b5f66", "#3d6fd8", "#7a3f8c", "#d9534f", "#0f9d8a", "#e0702a", "#6a5acd", "#c2185b", "#00838f"];

  const DEFAULT_LOOK = { size: "m", header: "app", radius: 14, lines: 6, showIcon: true, iconStyle: "inset", showTime: true, showDetails: true, showNumbers: true };

  function hash(text) {
    let value = 0;
    for (let index = 0; index < text.length; index++) value = (value * 31 + text.charCodeAt(index)) >>> 0;
    return value;
  }

  function appColor(item) {
    const key = item.bundleID || item.app || "";
    return key ? PALETTE[hash(key) % PALETTE.length] : KINDS.text.color;
  }

  function node(tag, className, text) {
    const element = document.createElement(tag);
    if (className) element.className = className;
    if (text !== undefined && text !== null) element.textContent = text;
    return element;
  }

  function ago(time, now) {
    const minutes = Math.floor((now - time) / 60000);
    if (!(minutes >= 1)) return "Just now";
    if (minutes < 60) return minutes + " min ago";
    const hours = Math.floor(minutes / 60);
    if (hours < 24) return hours === 1 ? "1 hour ago" : hours + " hours ago";
    const days = Math.floor(hours / 24);
    if (days < 7) return days === 1 ? "Yesterday" : days + " days ago";
    return new Date(time).toLocaleDateString(undefined, { day: "numeric", month: "short" });
  }

  /** A file's type from its extension, like PNG or PDF; a folder or a name without one has none. */
  function fileType(path) {
    const name = fileName(path);
    const dot = name.lastIndexOf(".");
    return dot > 0 && dot < name.length - 1 && name.length - dot <= 6 ? name.slice(dot + 1).toUpperCase() : null;
  }

  function size(bytes) {
    if (bytes === null || bytes === undefined) return null;
    if (bytes < 1000) return bytes + " bytes";
    const units = ["KB", "MB", "GB"];
    let value = bytes / 1000, unit = 0;
    while (value >= 1000 && unit < units.length - 1) { value /= 1000; unit++; }
    return (value < 10 ? value.toFixed(1) : Math.round(value)) + " " + units[unit];
  }

  function count(value, one, many) {
    return value.toLocaleString() + " " + (value === 1 ? one : many);
  }

  function fileName(path) {
    const parts = String(path || "").replace(/\/+$/, "").split("/");
    return parts[parts.length - 1] || path || "";
  }

  function folderName(path) {
    const parts = String(path || "").replace(/\/+$/, "").split("/");
    return parts.length > 1 ? parts[parts.length - 2] || "/" : "";
  }

  /**
   * A picture for a link, when there is an easy one: a YouTube video's
   * thumbnail, or the link itself when it ends in a picture or video file.
   * → { type: "image" | "video", src } or null.
   */
  function linkPreview(text) {
    let url;
    try { url = new URL(text.trim()); } catch (error) { return null; }
    if (!/^https?:$/.test(url.protocol)) return null;
    const site = url.hostname.replace(/^(www\.|m\.|music\.)/, "");
    let id = null;
    if (site === "youtu.be") id = url.pathname.slice(1).split("/")[0];
    else if (site === "youtube.com" || site === "youtube-nocookie.com") {
      const parts = url.pathname.split("/").filter(Boolean);
      if (parts[0] === "watch") id = url.searchParams.get("v");
      else if (["shorts", "embed", "live", "v"].includes(parts[0])) id = parts[1];
    }
    if (id && /^[\w-]{6,20}$/.test(id)) return { type: "image", src: "https://i.ytimg.com/vi/" + id + "/hqdefault.jpg" };
    const path = url.pathname.toLowerCase();
    if (/\.(png|jpe?g|gif|webp|avif|heic|bmp|svg)$/.test(path)) return { type: "image", src: url.href };
    if (/\.(mp4|m4v|mov|webm)$/.test(path)) return { type: "video", src: url.href };
    return null;
  }

  function host(url) {
    try {
      const parsed = new URL(/^[a-z][a-z0-9+.-]*:/i.test(url) ? url : "https://" + url);
      return parsed.hostname.replace(/^www\./, "") || url;
    } catch (error) {
      return url;
    }
  }

  function rgb(hex) {
    const match = /^#?([0-9a-f]{6})$/i.exec(String(hex || "").trim());
    if (!match) return null;
    const value = parseInt(match[1], 16);
    return [value >> 16, (value >> 8) & 255, value & 255];
  }

  /** The words a details line or a search can use, per kind. */
  function details(item) {
    const text = item.text || "";
    switch (item.kind) {
      case "code": {
        const lines = text.split("\n").length;
        return { title: null, rest: count(lines, "line", "lines") + " · " + count(item.characters ?? text.length, "character", "characters") };
      }
      case "link": return { title: item.title || null, rest: text };
      case "image": return { title: null, rest: [item.format, item.width && item.height ? item.width + " × " + item.height + " px" : null, size(item.bytes)].filter(Boolean).join(" · ") || "Image" };
      case "file": {
        const files = item.files && item.files.length ? item.files : [text];
        const more = files.length > 1 ? " and " + count(files.length - 1, "more", "more") : "";
        return { title: fileName(files[0]) + more, rest: [files.length === 1 ? fileType(files[0]) : null, folderName(files[0]), size(item.bytes)].filter(Boolean).join(" · ") };
      }
      case "color": {
        const value = rgb(text);
        return { title: null, rest: text.toUpperCase() + (value ? " · rgb(" + value.join(" ") + ")" : "") };
      }
      default: return { title: null, rest: count(item.characters ?? text.length, "character", "characters") };
    }
  }

  function pinMark() {
    const mark = node("span", "clip-card-pin");
    mark.setAttribute("title", "Pinned");
    mark.setAttribute("aria-label", "Pinned");
    return mark;
  }

  function appIcon(item, look) {
    const big = look && (look.iconStyle === "corner" || look.iconStyle === "larger");
    const box = node("span", "clip-card-icon");
    box.title = item.app || "";
    const letter = () => {
      box.replaceChildren(node("span", "clip-card-letter", (item.app || "?")[0].toUpperCase()));
      box.style.background = appColor(item);
    };
    if (item.bundleID && window.menu3 && typeof window.menu3.appIcon === "function") {
      // The corner styles draw it up to about 60 points, so ask for enough pixels.
      const image = window.menu3.appIcon(item.bundleID, big ? 64 : 30);
      image.setAttribute("draggable", "false");
      image.addEventListener("error", letter);
      box.append(image);
    } else {
      letter();
    }
    return box;
  }

  function body(item, look) {
    const text = item.text || "";
    const element = node("div", "clip-card-body");
    element.dataset.kind = item.kind;
    switch (item.kind) {
      case "code": {
        element.append(node("pre", null, text.split("\n").slice(0, look.lines + 2).join("\n")));
        break;
      }
      case "link": {
        element.style.setProperty("--tint", PALETTE[hash(host(text)) % PALETTE.length]);
        element.append(node("strong", "clip-card-host", host(text)), node("span", "clip-card-url", text));
        const preview = linkPreview(text);
        if (preview) {
          // The picture fills the body behind the words; if it can't load, the plain link card stays.
          const media = node(preview.type === "video" ? "video" : "img", "clip-card-media");
          media.setAttribute("draggable", "false");
          if (preview.type === "video") {
            media.muted = true;
            media.preload = "metadata";
            media.playsInline = true;
            media.src = preview.src + "#t=0.1";
            media.addEventListener("loadeddata", () => element.classList.add("has-media"));
          } else {
            media.alt = "";
            media.referrerPolicy = "no-referrer";
            media.src = preview.src;
            media.addEventListener("load", () => element.classList.add("has-media"));
          }
          media.addEventListener("error", () => media.remove());
          element.prepend(media);
        }
        break;
      }
      case "image":
      case "file": {
        if (item.thumb) {
          const image = node("img", "clip-card-thumb");
          image.alt = "";
          image.setAttribute("draggable", "false");
          image.src = item.thumb;
          element.append(image);
        } else {
          const name = fileName((item.files && item.files[0]) || text);
          const dot = name.lastIndexOf(".");
          const doc = node("span", "clip-card-doc", dot > 0 && name.length - dot <= 6 ? name.slice(dot + 1).toUpperCase() : "");
          element.append(doc);
        }
        break;
      }
      case "color": {
        const swatch = node("span", "clip-card-swatch");
        swatch.style.background = rgb(text) ? text : "transparent";
        element.append(swatch);
        break;
      }
      default: element.append(node("p", null, text));
    }
    return element;
  }

  function clipboardCard(item, look, index) {
    look = Object.assign({}, DEFAULT_LOOK, look || {});
    const kind = KINDS[item.kind] || KINDS.text;
    const [width, height] = SIZES[look.size] || SIZES.m;
    const card = node("div", "clip-card");
    card.dataset.id = item.id;
    card.dataset.kind = item.kind;
    card.dataset.header = look.header;
    // "corner" (Large): the icon fills the card's top corner, still square.
    // "larger": its shape reaches the band's top, right and bottom, with a faded copy to its left.
    card.dataset.icon = ["corner", "larger"].includes(look.iconStyle) ? look.iconStyle : "inset";
    card.setAttribute("role", "option");
    card.setAttribute("aria-selected", "false");
    card.style.setProperty("--card-w", width + "px");
    card.style.setProperty("--card-h", height + "px");
    card.style.setProperty("--card-radius", Math.min(20, Math.max(4, Number(look.radius) || 14)) + "px");
    card.style.setProperty("--card-lines", String(Math.min(9, Math.max(2, Number(look.lines) || 6))));
    card.style.setProperty("--head", look.header === "kind" ? kind.color : appColor(item));
    if (item.pinned) card.classList.add("pinned");

    // A custom name takes the kind's place, and the kind joins the time below it.
    const what = node("div", "clip-card-what");
    const title = node("strong", null, item.name || kind.name);
    if (item.name) { card.classList.add("named"); title.title = item.name; }
    if (item.pinned) title.append(pinMark());
    what.append(title);
    if (look.showTime || item.name) {
      const words = [item.name ? kind.name : null, look.showTime ? ago(item.copiedAt, Date.now()) : null].filter(Boolean).join(" · ");
      const time = node("small", null, words);
      time.title = new Date(item.copiedAt).toLocaleString();
      what.append(time);
    }
    const head = node("div", "clip-card-head");
    head.append(what);
    if (look.showIcon && (item.app || item.bundleID)) {
      // Larger: a faded copy of the icon sits behind the band, showing a little to the icon's left.
      if (look.iconStyle === "larger" && item.bundleID && window.menu3 && typeof window.menu3.appIcon === "function") {
        const ghost = window.menu3.appIcon(item.bundleID, 64);
        ghost.className = "clip-card-ghost";
        ghost.alt = "";
        ghost.setAttribute("aria-hidden", "true");
        ghost.setAttribute("draggable", "false");
        ghost.addEventListener("error", () => ghost.remove());
        head.prepend(ghost);
      }
      head.append(appIcon(item, look));
    }
    card.append(head, body(item, look));

    if (look.showDetails) {
      const words = details(item);
      const foot = node("div", "clip-card-foot");
      if (words.title) foot.append(node("b", null, words.title));
      if (words.rest) foot.append(node("span", null, words.rest));
      card.append(foot);
    }
    if (look.showNumbers && index >= 0 && index < 9) card.append(node("span", "clip-card-key", "⌘" + (index + 1)));

    const label = [item.name, kind.name, item.title, item.kind === "image" ? null : item.text, item.app ? "from " + item.app : null, item.pinned ? "pinned" : null].filter(Boolean).join(", ");
    card.setAttribute("aria-label", label.length > 160 ? label.slice(0, 157) + "…" : label);
    return card;
  }

  clipboardCard.sizes = SIZES;
  clipboardCard.kinds = KINDS;
  clipboardCard.defaultLook = DEFAULT_LOOK;
  clipboardCard.details = details;
  clipboardCard.ago = ago;
  clipboardCard.host = host;
  window.clipboardCard = clipboardCard;
})();
