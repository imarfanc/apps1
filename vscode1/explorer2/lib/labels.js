const { views, configuration } = require('../package.json').contributes;

// Use the same labels as the editor's view headers in webviews and notices.
const filesTitle = views.explorer[0].name;
const changesTitle = views.scm[0].name;
const optionsTitle = configuration[0].title + ' Options';
function escapeHtml(text) {
  return text.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;').replaceAll('"', '&quot;');
}

module.exports = { filesTitle, changesTitle, optionsTitle, escapeHtml };
