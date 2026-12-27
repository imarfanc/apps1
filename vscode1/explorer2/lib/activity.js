const vscode = require('vscode');
const { contributes } = require('../package.json');
const { get, schema } = require('./preferences');

// Activity Bar icons are declared per container. Only the chosen container
// has an enabled view. All variants share one tree, selection and Git watcher.
function variants(name) {
  const property = schema['explorer2.' + name + 'ActivityBarIcon'];
  return property.enum.map((value, index) => {
    const container = 'explorer2-' + name + (index ? '-' + value : '');
    const [view] = contributes.views[container];
    return { value, container, id: view.id, icon: view.icon };
  });
}

function activityBar(context, name, tree) {
  const entries = variants(name);
  for (const entry of entries.slice(1)) {
    context.subscriptions.push(vscode.window.registerWebviewViewProvider(entry.id, tree.view));
  }
  const selected = () => {
    const value = get('explorer2.' + name + 'ActivityBarIcon');
    return entries.find((entry) => entry.value === value) || entries[0];
  };
  const enabled = () => get('explorer2.' + name + 'InActivityBar');
  const show = () => vscode.commands.executeCommand('workbench.view.extension.' + selected().container);
  async function update() {
    const choice = selected();
    const previous = tree.view.focusId;
    const reopen = previous && previous !== choice.id && tree.view.visible && enabled();
    tree.view.focusId = choice.id;
    await Promise.all([
      vscode.commands.executeCommand('setContext', 'explorer2.hide.' + name, !enabled()),
      vscode.commands.executeCommand('setContext', 'explorer2.icon.' + name, choice === entries[0] ? '' : choice.value),
    ]);
    if (reopen) await show();
  }
  return { update, show, enabled };
}

module.exports = { activityBar, variants };
