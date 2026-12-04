import test from 'node:test';
import assert from 'node:assert/strict';
import {build} from 'esbuild';
import {mkdir,mkdtemp,writeFile,rm} from 'node:fs/promises';
import {JSDOM} from 'jsdom';
import {pathToFileURL} from 'node:url';
import path from 'node:path';
test('guide hides content from guests and clears it on sign-out',async()=>{
 const dom=new JSDOM('<div id="root"></div>',{url:'https://kyngcup.test/admin/guide/'});
 Object.assign(globalThis,{window:dom.window,document:dom.window.document,IS_REACT_ACT_ENVIRONMENT:true});
 let user=null,listener,reads=0;
 globalThis.__guideClient={auth:{getUser:async()=>({data:{user}}),onAuthStateChange:cb=>{listener=cb;return {data:{subscription:{unsubscribe(){}}}}}},from(){reads++;return {select(){return this},eq(){return this},maybeSingle:async()=>({data:{content:{title:'Private guide',intro:'Example',path:'Admin',before:'Check',sections:[],note:'Help',caption:''},image_data:null}})}}};
 await mkdir(path.resolve('tmp'),{recursive:true});
 const tmp=await mkdtemp(path.resolve('tmp/guide-'));
 let root;
 try{
 const result=await build({entryPoints:['app/admin/guide/page.tsx'],bundle:true,write:false,platform:'node',format:'esm',packages:'external',jsx:'automatic',loader:{'.css':'empty'},plugins:[{name:'fixture',setup(b){b.onResolve({filter:/^@\/lib\/supabase$/},()=>({path:'client',namespace:'fixture'}));b.onLoad({filter:/.*/,namespace:'fixture'},()=>({contents:'export const supabase=globalThis.__guideClient;'}));}}]});
 await writeFile(path.join(tmp,'page.mjs'),result.outputFiles[0].contents);
 const {default:Page}=await import(pathToFileURL(path.join(tmp,'page.mjs')));
 const {createElement,act}=await import('react');const {createRoot}=await import('react-dom/client');
 const settle=async()=>{await act(async()=>{await new Promise(r=>setTimeout(r,25))})};
 root=createRoot(document.getElementById('root'));await act(async()=>root.render(createElement(Page)));await settle();
 assert.equal(reads,0);assert.match(document.body.textContent,/Войдите/);
 user={id:'approved'};await act(async()=>listener('SIGNED_IN'));await settle();await settle();assert.match(document.body.textContent,/Private guide/);
 user=null;await act(async()=>listener('SIGNED_OUT'));assert.doesNotMatch(document.body.textContent,/Private guide/);await settle();
 await act(async()=>root.unmount());root=null;
 }finally{dom.window.close();delete globalThis.__guideClient;await rm(tmp,{recursive:true,force:true})}
});
