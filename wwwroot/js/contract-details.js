/* SnapLease: navigation for the six contract tabs. No fabricated API calls. */
(()=>{'use strict';const root=document.getElementById('contract-page');if(!root)return;
const tabs=[...root.querySelectorAll('.contract-tab[data-tab]')];
const panels=[...root.querySelectorAll('[data-panel]')];
function activate(name){if(!tabs.some(t=>t.dataset.tab===name))name='overview';
 tabs.forEach(t=>{const on=t.dataset.tab===name;t.classList.toggle('active',on);t.setAttribute('aria-selected',String(on));t.tabIndex=on?0:-1;});
 panels.forEach(p=>{p.hidden=!(p.dataset.panel===name||(name==='equipment'&&p.dataset.panel==='equipment-handover-extra'));});
 try{history.replaceState(null,'',location.pathname+location.search+'#'+name);}catch(_){}}
root.addEventListener('click',e=>{const target=e.target.closest('[data-tab],[data-contract-tab]');if(!target||!root.contains(target))return;const name=target.dataset.tab||target.dataset.contractTab;if(name==='handover')activate('equipment');else activate(name);});
activate(location.hash.slice(1));
window.addEventListener('hashchange',()=>activate(location.hash.slice(1)));
root.querySelectorAll('input[type=file]').forEach(input=>{input.addEventListener('change',()=>{const preview=input.closest('.contract-inner')?.querySelector('.contract-previews');if(!preview)return;preview.replaceChildren();[...input.files].filter(f=>f.type.startsWith('image/')).slice(0,8).forEach(file=>{const url=URL.createObjectURL(file),img=document.createElement('img');img.src=url;img.alt=file.name;img.style.cssText='width:90px;height:80px;object-fit:cover;border-radius:8px;margin:4px';img.onload=()=>URL.revokeObjectURL(url);preview.append(img);});});});
})();
