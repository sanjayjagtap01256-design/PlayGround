const http = require('http');
const fs = require('fs');
const path = require('path');
const root = __dirname;
const types = {'.html':'text/html','.js':'text/javascript','.css':'text/css','.png':'image/png','.jpg':'image/jpeg','.svg':'image/svg+xml'};
http.createServer((req,res)=>{
  let file = path.join(root, req.url === '/' ? 'index.html' : decodeURIComponent(req.url.split('?')[0]).replace(/^\//,''));
  if (!file.startsWith(root)) { res.statusCode=403; return res.end(); }
  fs.readFile(file,(err,data)=>{ if(err){res.statusCode=404;res.end('Not found')}else{res.setHeader('Content-Type',types[path.extname(file)]||'application/octet-stream');res.end(data)}});
}).listen(3002,'0.0.0.0',()=>console.log('Family World running at http://localhost:3002'));
