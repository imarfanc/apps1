function parseJsonc(source) {
  // Match strings first so comment markers inside quoted text stay intact.
  const json = source.replace(/"(?:[^"\\]|\\.)*"|\/\/[^\r\n]*|\/\*[\s\S]*?\*\//g,
    (part) => part.startsWith('/') ? part.replace(/[^\r\n]/g, ' ') : part);
  return JSON.parse(json);
}

module.exports = { parseJsonc };
