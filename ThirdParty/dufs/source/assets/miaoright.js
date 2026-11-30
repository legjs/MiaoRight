'use strict';
const $=id=>document.getElementById(id);
const words={zh:{brand:'局域网共享',http:'HTTP 连接未加密。仅在可信的局域网中使用，请勿重复使用重要账号的密码。',login:'登录共享',loginDetail:'使用这台 Mac 的共享管理者提供的账号。',username:'用户名',password:'密码',signIn:'登录',accountLogin:'账号登录',guestBrowse:'匿名浏览',logout:'退出登录',all:'共享项目',empty:'这里还没有文件。',noItems:'暂无共享内容。',noShares:'当前账号没有可访问的共享，请联系共享管理者。',download:'下载',remove:'删除',upload:'上传文件',uploadFolder:'上传文件夹',folder:'新建文件夹',read:'只读',write:'可上传和新建',overwrite:'可覆盖',delete:'可删除',folderName:'新文件夹名称',deleteConfirm:'确认删除此项目？该操作会修改 Mac 上的原文件。',replaceConfirm:'已存在同名文件，确认覆盖？',conflict:'名称已存在，未覆盖原文件。',failed:'操作失败',cancel:'取消传输',cancelled:'已取消，原文件保持不变。',done:'传输完成',footer:'文件由这台 Mac 直接提供 · 妙右 / MiaoRight · 文件服务基于 Dufs',working:'正在传输',drop:'拖放文件可上传',uploadFailure:'上传失败；未完成文件不会发布。'},en:{brand:'LAN Sharing',http:'HTTP is not encrypted. Use a trusted LAN and a password you do not use for important accounts.',login:'Sign in to shared files',loginDetail:'Use the account provided by the owner of this Mac.',username:'Username',password:'Password',signIn:'Sign In',accountLogin:'Sign In',guestBrowse:'Browse as Guest',logout:'Sign Out',all:'Shared Items',empty:'This folder is empty.',noItems:'No shared items yet.',noShares:'No shared items are available to this account. Contact the owner.',download:'Download',remove:'Delete',upload:'Upload Files',uploadFolder:'Upload Folder',folder:'New Folder',read:'Read only',write:'Upload and create',overwrite:'Overwrite allowed',delete:'Delete allowed',folderName:'New folder name',deleteConfirm:'Delete this item? This changes the original file on the Mac.',replaceConfirm:'A file with this name exists. Replace it?',conflict:'Name already exists. The original was not replaced.',failed:'Operation failed',cancel:'Cancel Transfer',cancelled:'Cancelled. Original files were kept.',done:'Transfer complete',footer:'Files served directly from this Mac · MiaoRight · File service powered by Dufs',working:'Transferring',drop:'Drop files to upload',uploadFailure:'Upload failed. Incomplete files are not published.'}};
let language=navigator.language.startsWith('zh')?'zh':'en',shares=[],current=null,relative='',busy=false,cancelled=false,xhr=null,transferResult=null,guestAvailable=false,hasAccount=false;
const t=k=>words[language][k];
function labels(){document.documentElement.lang=language;$('language').value=language;for(const[id,key]of Object.entries({'brand-detail':'brand','http-note':'http','login-title':'login','login-detail':'loginDetail','username-label':'username','password-label':'password','sign-in':'signIn',logout:'logout','guest-login':'guestBrowse','new-folder':'folder','upload-files':'upload','upload-folder':'uploadFolder',cancel:'cancel',footer:'footer'}))$(id).textContent=t(key);if(!hasAccount)$('logout').textContent=t('accountLogin');if(transferResult)$('transfer-title').textContent=t(transferResult);}
function error(message){$('error').textContent=message||'';$('error').hidden=!message;}
async function api(url,options={}){const res=await fetch(url,{...options,credentials:'same-origin'});if(res.status===401){showLogin();throw Error(t('signIn'));}if(!res.ok)throw Error(res.status===409?t('conflict'):`${t('failed')} (${res.status})`);return res;}
function showLogin(){$('login').hidden=false;$('browser').hidden=true;$('logout').hidden=true;$('guest-login').hidden=!guestAvailable;shares=[];current=null;}
function route(){const parts=location.hash.replace(/^#\/?/,'').split('/');const id=parts.shift();current=shares.find(s=>s.id===id)||null;relative=parts.filter(Boolean).map(p=>decodeURIComponent(p)).join('/');render().catch(e=>error(e.message));}
function href(path){return '/s/'+current.id+'/'+path.split('/').filter(Boolean).map(encodeURIComponent).join('/');}
function navigate(path){location.hash='/'+current.id+'/'+path.split('/').filter(Boolean).map(encodeURIComponent).join('/');}
function icon(folder){const svg=document.createElementNS('http://www.w3.org/2000/svg','svg');svg.setAttribute('viewBox','0 0 24 24');const path=document.createElementNS(svg.namespaceURI,'path');path.setAttribute('d',folder?'M3 7V5h7l2 2h9v13H3Z':'M6 3h8l4 4v14H6ZM14 3v5h4');svg.append(path);return svg;}
function link(text,hash){const a=document.createElement('a');a.textContent=text;a.href=hash;return a;}
const previewExtensions=new Set(['png','jpg','jpeg','gif','webp','bmp','ico','avif','pdf','txt','log','md','markdown','csv','json','xml','mp4','m4v','webm','mov','ogv','mp3','m4a','aac','wav','ogg','oga','flac']);const canPreview=name=>previewExtensions.has(String(name).split('.').pop().toLowerCase());
function row(name,isFolder,size,modified,open,download,remove,preview=false){const r=document.createElement('div');r.className='file-row';const a=document.createElement('a');a.className='file-name';a.append(icon(isFolder),document.createTextNode(name));a.href=download||'#';if(open)a.onclick=e=>{e.preventDefault();open();};if(download&&preview){a.target='_blank';a.rel='noopener';}else if(download)a.setAttribute('download','');r.append(a);for(const text of [size,modified]){const m=document.createElement('span');m.className='meta';m.textContent=text;r.append(m);}const actions=document.createElement('div');actions.className='file-actions';if(download){const d=link(t('download'),download);d.setAttribute('download','');actions.append(d);}if(remove){const b=document.createElement('button');b.textContent=t('remove');b.onclick=remove;actions.append(b);}r.append(actions);$('listing').append(r);}
function formatSize(bytes){if(bytes===null||bytes===undefined)return'';if(bytes<1024)return bytes+' B';const unit=Math.min(3,Math.floor(Math.log(bytes)/Math.log(1024)));return (bytes/1024**unit).toFixed(1)+' '+['B','KB','MB','GB'][unit];}
async function refresh(){const res=await api('/api/shares');hasAccount=res.headers.get('x-miaoright-user')==='account';guestAvailable=res.headers.get('x-miaoright-anonymous-enabled')==='true';shares=await res.json();labels();$('login').hidden=true;$('browser').hidden=false;$('logout').hidden=!hasAccount&&res.headers.get('x-miaoright-accounts-enabled')!=='true';route();}
async function render(){error('');$('listing').replaceChildren();$('breadcrumb').replaceChildren();$('upload-tools').hidden=!(current?.directory&&current.permissions.upload);$('permission').textContent=current?[current.permissions.upload?t('write'):t('read'),...(current.permissions.overwrite?[t('overwrite')]:[]),...(current.permissions.delete?[t('delete')]:[])].join(' · '):'';$('breadcrumb').append(link(t('all'),'#/'));if(!current){for(const s of shares)row(s.name,s.directory,'','',()=>{location.hash='/'+s.id+'/';},null,null);if(!shares.length)empty(t(hasAccount?'noShares':'noItems'));return;}$('breadcrumb').append(document.createTextNode(' / '),link(current.name,'#/'+current.id+'/'));let accumulated='';for(const part of relative.split('/').filter(Boolean)){accumulated+=(accumulated?'/':'')+part;$('breadcrumb').append(document.createTextNode(' / '),link(part,'#/'+current.id+'/'+accumulated.split('/').map(encodeURIComponent).join('/')));}if(!current.directory){row(current.name,false,'','',null,href(''),null,canPreview(current.name));return;}const data=await(await api(href(relative)+(relative?'/':'')+'?json')).json();for(const item of data.paths){const folder=item.path_type==='Dir'||item.path_type==='SymlinkDir';const path=[relative,item.name].filter(Boolean).join('/');const fileName=path.split('/').pop();row(fileName,folder,folder?'':formatSize(item.size),new Date(item.mtime).toLocaleDateString(),folder?()=>navigate(path):null,folder?null:href(path),current.permissions.delete?async()=>{if(!confirm(t('deleteConfirm')))return;try{await api(href(path),{method:'DELETE'});await render();}catch(e){error(e.message);}}:null,!folder&&canPreview(fileName));}if(!data.paths.length)empty(t('empty'));}
function empty(text){const p=document.createElement('p');p.className='empty';p.textContent=text;$('listing').append(p);}
$('login-form').onsubmit=async e=>{e.preventDefault();error('');$('sign-in').disabled=true;try{const res=await fetch('/api/login',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({username:$('username').value,password:$('password').value})});$('password').value='';if(!res.ok)throw Error(await res.text());await refresh();}catch(e){error(e.message);}finally{$('sign-in').disabled=false;}};
$('logout').onclick=async()=>{if(xhr)xhr.abort();cancelled=true;if(!hasAccount){showLogin();return;}await fetch('/api/logout',{method:'POST'});location.hash='';await refresh().catch(()=>{});};
$('guest-login').onclick=()=>refresh().catch(e=>error(e.message));
$('language').onchange=()=>{language=$('language').value;labels();if(!$('browser').hidden)route();};
$('new-folder').onclick=async()=>{const name=prompt(t('folderName'));if(!name)return;if(name==='.'||name==='..'||/[\/\\\0]/.test(name)){error(t('failed'));return;}try{await api(href([relative,name].filter(Boolean).join('/')),{method:'MKCOL'});await render();}catch(e){error(e.message);}};
$('upload-files').onclick=()=>$('files').click();$('upload-folder').onclick=()=>$('folder').click();
$('files').onchange=e=>upload([...e.target.files]);$('folder').onchange=e=>upload([...e.target.files]);$('cancel').onclick=()=>{cancelled=true;if(xhr)xhr.abort();};
async function upload(files){
  if(busy||!current?.directory||!current.permissions.upload)return;
  const destination=current,base=relative;
  const target=path=>'/s/'+destination.id+'/'+path.split('/').filter(Boolean).map(encodeURIComponent).join('/');
  busy=true;cancelled=false;transferResult=null;error('');$('transfer').hidden=false;$('cancel').hidden=false;
  for(const id of ['new-folder','upload-files','upload-folder'])$(id).disabled=true;
  try{
    for(let i=0;i<files.length;i++){
      if(cancelled)break;
      const candidate=files[i],file=candidate.file||candidate,name=candidate.path||file.webkitRelativePath||file.name;
      const path=[base,name].filter(Boolean).join('/'),url=target(path);
      $('transfer-title').textContent=t('working')+` ${i+1}/${files.length}`;$('transfer-detail').textContent=name;$('progress').value=0;
      if(candidate.directory){await api(url,{method:'MKCOL'});continue;}
      if(file.size>destination.maxUploadBytes)throw Error(language==='zh'?'文件超过上传大小限制。':'File exceeds the upload size limit.');
      const exists=await fetch(url,{method:'HEAD'});
      if(exists.ok){if(!destination.permissions.overwrite)throw Error(t('conflict')+' '+name);if(!confirm(name+'\n'+t('replaceConfirm')))continue;}
      await new Promise((resolve,reject)=>{
        xhr=new XMLHttpRequest();xhr.open('PUT',url);
        xhr.upload.onprogress=e=>{if(e.lengthComputable)$('progress').value=e.loaded/e.total*100;};
        xhr.onload=()=>xhr.status>=200&&xhr.status<300?resolve():reject(Error(xhr.status===409?t('conflict'):`${t('uploadFailure')} (${xhr.status})`));
        xhr.onerror=()=>reject(Error(t('uploadFailure')));xhr.onabort=()=>reject(Error(t('cancelled')));xhr.send(file);
      });
    }
    transferResult=cancelled?'cancelled':'done';$('transfer-title').textContent=t(transferResult);
  }catch(e){if(cancelled)transferResult='cancelled';$('transfer-title').textContent=e.message;}
  finally{busy=false;xhr=null;$('cancel').hidden=true;$('files').value='';$('folder').value='';for(const id of ['new-folder','upload-files','upload-folder'])$(id).disabled=false;await render();}
}
async function collectDroppedEntry(entry,parent,files){
  const path=parent+entry.name;
  if(entry.isFile){const file=await new Promise((resolve,reject)=>entry.file(resolve,reject));files.push({file,path});return;}
  if(entry.isDirectory){files.push({directory:true,path});const reader=entry.createReader();for(;;){const batch=await new Promise((resolve,reject)=>reader.readEntries(resolve,reject));if(!batch.length)break;for(const child of batch)await collectDroppedEntry(child,path+'/',files);}}
}
for(const event of ['dragenter','dragover'])$('drop-zone').addEventListener(event,e=>{if(current?.permissions.upload){e.preventDefault();$('drop-zone').classList.add('dragging');}});
$('drop-zone').addEventListener('dragleave',()=>$('drop-zone').classList.remove('dragging'));
$('drop-zone').addEventListener('drop',async e=>{
  e.preventDefault();$('drop-zone').classList.remove('dragging');if(busy||!current?.permissions.upload)return;
  const entries=[...e.dataTransfer.items].map(item=>item.webkitGetAsEntry?.()).filter(Boolean);
  const ordinary=[...e.dataTransfer.files];
  try{if(entries.length){const files=[];for(const entry of entries)await collectDroppedEntry(entry,'',files);await upload(files);}else await upload(ordinary);}catch(e){error(e.message);}
});
window.addEventListener('hashchange',route);labels();refresh().catch(()=>{});
