'use strict';
const {h, createRoot, useState, SidebarProvider, Sidebar, SidebarHeader, SidebarContent,
  SidebarGroup, SidebarGroupContent, SidebarMenu, SidebarMenuItem, SidebarMenuButton,
  SidebarFooter, SearchField, Select, Button} = UI;
const send = (action, fields = {}) => window.webkit.messageHandlers.libraryUI.postMessage({action, ...fields});
const root = createRoot(document.getElementById('root'));
const icon = name => h('span', {className:'icon', 'aria-hidden':true,
  style:{maskImage:`var(--icon-${name}, url(svgs/${name}.svg))`}});

function AppIcon({app}) {
  const [failed, setFailed] = useState(null);
  const svg = app.icon;
  // Treat catalog artwork as an image, never as markup in the privileged sidebar.
  if (svg && svg.length <= 65536 && svg !== failed && /^[A-Za-z0-9+/]+={0,2}$/.test(svg)) {
    return h('img', {className:'app-icon', src:`data:image/svg+xml;base64,${svg}`,
      alt:'', draggable:false, onError:() => setFailed(svg)});
  }
  return h('i', {'aria-hidden':true,'data-letter':Array.from(app.name)[0]?.toUpperCase()});
}

function moveFocus(event) {
  const field = document.getElementById('search');
  if (!field) return;
  if (event.key === 'Escape') {
    event.preventDefault();
    event.stopPropagation();
    document.getElementById('search-toggle').click();
  } else if (document.activeElement === field) {
    const first = document.querySelector('#apps .app');
    if (event.key === 'ArrowDown') { event.preventDefault(); first?.focus(); }
    if (event.key === 'Enter' && !event.isComposing) first?.click();
  }
}
document.addEventListener('keydown', moveFocus, true);

function Library({catalogs, active, activeLink = -1, libraries, library, status, searching, loading}) {
  const [search, setSearch] = useState('');
  const query = search.trim().toLowerCase();
  const groups = [];
  let count = 0;
  for (const {name} of libraries) {
    if (!searching && name !== library) continue;
    const rows = [];
    function row(app, link = null, index = null) {
      const selected = library === name && active === app.id &&
        (searching || (index ?? -1) === activeLink);
      rows.push(h(SidebarMenuItem, {key:JSON.stringify([app.id,index])},
        h(SidebarMenuButton, {
          className:link ? 'link' : 'app', 'data-app':app.id, 'data-link':index,
          title:link ? link.url : app.about || app.name,
          isActive:selected, 'aria-current':selected ? 'page' : undefined,
          onClick:() => send('open', {library:name,id:app.id,link:index})
        }, link ? h('i', {'aria-hidden':true,'data-letter':'↳'}) : h(AppIcon, {app}),
        h('span', null, link ? link.label : app.name))));
    }
    if (!Object.hasOwn(catalogs, name)) continue;
    let group = "";
    for (const app of catalogs[name]) {
      if (query && ![app.name,app.about,app.group,app.url,...app.tags].join(' ').toLowerCase().includes(query)) continue;
      if (!searching && app.group && group !== app.group) {
        group = app.group;
        rows.push(h('li', {key:`group:${group}`, className:'source',role:'heading','aria-level':2},group));
      }
      count++;
      row(app);
      if (!searching && active === app.id) app.links.forEach((link,i) => row(app,link,i));
    }
    if (rows.length) groups.push(h(SidebarGroup,{key:name,'data-library':name},
      searching && h('h2',{className:'source'},name),
      h(SidebarGroupContent,null,h(SidebarMenu,null,rows))));
  }
  const checking = searching && loading;
  const empty = !searching ? status : checking ? 'Checking libraries…' :
    !Object.keys(catalogs).length ? 'No libraries available. Check Settings.' :
    query ? `No apps match “${search.trim()}”` : 'No apps available';
  const summary = !searching ? status : checking ? 'Checking…' : `${count} ${count === 1 ? 'app' : 'apps'}`;
  const searchLabel = searching ? 'Close search' : 'Search all libraries';
  return h(SidebarProvider, {shortcut:false, breakpoint:0, style:{'--lg-sidebar-width':'100vw','--lg-sidebar-inset':'0px'}},
    h(Sidebar, {id:'library-sidebar',collapsible:'none','aria-label':'Library apps'},
      h(SidebarHeader, {style:{padding:'42px 10px 8px'}},
        h(Button,{id:'search-toggle',size:'sm','aria-label':searchLabel,title:searchLabel,
          'aria-expanded':searching,icon:icon(searching ? 'close' : 'search'),
          onClick:()=>send('search',{enabled:!searching})}),
        searching ? h(SearchField, {id:'search',autoFocus:true,'aria-label':'Search all libraries',
          placeholder:'Search all libraries',value:search,onValueChange:setSearch}) :
        libraries.length > 0 && h('div', {id:'library',role:'group','aria-label':'Library'},
          libraries.length === 2 ? libraries.map(({name}) =>
            // The visible short name stays the accessible name; the tooltip gives the folder name.
            h(Button, {key:name, size:'md', title:name,
              'aria-pressed':library === name, variant:library === name ? 'filled' : 'glass',
              onClick:() => { if (library !== name) send('switch',{id:name}); }},
              h('span',null,name.replace(/^library(\d.*)$/, 'Library $1')))) :
          h(Select, {'aria-label':'Library',value:library, disabled:!library,style:{width:'100%'},
            items:libraries.map(({name}) => ({value:name,label:name})), onValueChange:id => send('switch',{id})}))),
      h(SidebarContent, {id:'apps'}, groups.length ? groups : h('p',{className:'empty'},empty)),
      h(SidebarFooter, {id:'footer'},
        // The empty list already shows the status, so the footer stays quiet then.
        h('span', {id:'status', role:'status', title:summary}, groups.length || query ? summary : ''),
        h(Button,{id:'refresh',size:'sm','aria-label':'Refresh catalog',title:'Refresh catalog (⌘R)',
          icon:icon('refresh'),onClick:()=>send('refresh')}),
        h(Button,{id:'finder',size:'sm','aria-label':'Show in Finder',title:'Show library folder in Finder',
          disabled:!library,icon:icon('folder'),onClick:()=>send('finder')}),
        h(Button,{id:'settings',size:'sm','aria-label':'Library Settings',title:'Library Settings (⌘,)',
          icon:icon('settings'),onClick:()=>send('settings')}))));
}
window.render = state => {
  const closing = !state.searching && document.getElementById('search');
  const render = () => root.render(h(Library,{...state,key:state.searching ? 'search' : `library:${state.library}`}));
  if (closing) {
    UI.flushSync(render);
    document.getElementById('search-toggle').focus();
  } else render();
};
