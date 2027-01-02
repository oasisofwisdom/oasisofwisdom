// Restricted relay for the church's own published podcast files, not a general URL proxy.
const origin = 'https://www.oowbc.com.ng';
const allowedOrigins = new Set([origin,'https://oowbc.com.ng']);
const MAX = 100 * 1024 * 1024;
const allowedHost = (u: URL) => u.protocol === 'https:' && !u.username && !u.password && !u.port && (u.hostname === 'anchor.fm' || u.hostname === 'd3ctxlq1ktw2nl.cloudfront.net');
Deno.serve(async (req: Request) => {
  const requestedOrigin = req.headers.get('Origin') || '';
  const cors = {'Access-Control-Allow-Origin': allowedOrigins.has(requestedOrigin) ? requestedOrigin : origin,'Access-Control-Allow-Headers':'authorization,apikey,content-type','Access-Control-Allow-Methods':'GET, OPTIONS','Vary':'Origin','Cache-Control':'no-store'};
  const error = (message: string, status: number) => new Response(message,{status,headers:cors});
  try {
    if(req.method==='OPTIONS')return new Response(null,{status:204,headers:cors});
    if(req.method!=='GET')return error('Method not allowed',405);
    const auth = req.headers.get('Authorization') || '';
    if(!auth.startsWith('Bearer '))return error('Sign in to My Oasis to download.',401);
    const base = Deno.env.get('SUPABASE_URL')!, key = Deno.env.get('SUPABASE_ANON_KEY')!;
    const user = await fetch(base+'/auth/v1/user',{headers:{apikey:key,Authorization:auth}});
    if(!user.ok)return error('Sign in to My Oasis to download.',401);
    const me=await user.json();if(!me.id||me.is_anonymous||!me.email_confirmed_at)return error('Verify your My Oasis account first.',403);
    const id=new URL(req.url).searchParams.get('id')||'';
    if(!/^[a-zA-Z0-9_-]{1,240}$/.test(id))return error('Invalid episode',400);
    const catalog=await fetch(base+'/rest/v1/oasis_media_status?select=podcast_episodes&id=eq.true',{headers:{apikey:key,Authorization:auth}});
    if(!catalog.ok)return error('Catalogue unavailable',502);
    const rows=await catalog.json(),episode=rows[0]?.podcast_episodes?.find((x: {id: string})=>String(x.id)===id);
    if(!episode?.audio)return error('Episode unavailable',404);
    let url=new URL(episode.audio);
    if(!allowedHost(url)||url.hostname!=='anchor.fm'||!url.pathname.startsWith('/s/b3f408cc/podcast/play/'))return error('Unsupported podcast source',422);
    // Anchor supplies the encoded original media URL at the end of the official enclosure.
    const direct=decodeURIComponent(url.pathname.split('/').at(-1)||'');
    if(direct.startsWith('https://')){const u=new URL(direct);if(allowedHost(u)&&u.hostname==='d3ctxlq1ktw2nl.cloudfront.net')url=u}
    let upstream: Response|undefined;
    for(let n=0;n<5;n++){
      if(!allowedHost(url))return error('Unsupported podcast redirect',422);
      upstream=await fetch(url,{redirect:'manual',headers:{Accept:'audio/*'}});
      if(upstream.status<300||upstream.status>=400)break;
      const redirect=upstream.headers.get('location');await upstream.body?.cancel();if(!redirect)return error('Podcast unavailable',502);url=new URL(redirect,url);
    }
    if(!upstream?.ok||!upstream.body)return error('Podcast unavailable',502);
    const type=(upstream.headers.get('content-type')||'').split(';')[0];
    const length=Number(upstream.headers.get('content-length')||0);
    if(!/^audio\//i.test(type)&&type!=='application/octet-stream'){await upstream.body.cancel();return error('Invalid audio response',502)}
    if(!length||length>MAX){await upstream.body.cancel();return error('Audio is too large for an offline download',413)}
    let size=0;
    const body=upstream.body.pipeThrough(new TransformStream({transform(chunk,controller){size+=chunk.byteLength;if(size>MAX)throw new Error('Download size exceeded');controller.enqueue(chunk)}}));
    return new Response(body,{headers:{...cors,'Content-Type':type,'Content-Length':String(length),'X-Content-Type-Options':'nosniff'}});
  }catch{return error('Podcast download unavailable. Try again.',502)}
});
