// Admin-only navigation: keep one dashboard overview entry beneath any section.
// No member data, form answers or authentication information enters browser history.
(function(g){
'use strict';
function create({history,location,allowed,onChange}){
 const home='overview';
 const valid=id=>allowed(id)?id:home;
 const current=()=>valid(location.hash.slice(1)||home);
 const state=id=>({oasisAdminNavigation:true,section:id});
 const url=id=>location.pathname+location.search+(id===home?'':'#'+id);
 const write=(method,id)=>history[method](state(id),'',url(id));
 function start(){
  const id=current(),previous=history.state;
  // Direct section links need an overview underneath; a reload already has one.
  if(id!==home&&previous?.oasisAdminNavigation===true&&previous.section===id){onChange(id);return;}
  write('replaceState',home);
  if(id!==home)write('pushState',id);
  onChange(id);
 }
 function go(requested){
  const id=valid(requested),from=current();
  if(id===from)return;
  if(id===home){
   if(history.state?.oasisAdminNavigation===true&&history.state.section===from){history.back();return;}
   write('replaceState',home);
  }else write(from===home?'pushState':'replaceState',id);
  onChange(id);
 }
 function pop(){
  const id=current();
  if(id===home&&location.hash)write('replaceState',home);
  onChange(id);
 }
 function reset(){write('replaceState',home)}
 return {start,go,pop,reset};
}
g.OasisAdminNavigation={create};
})(window);
