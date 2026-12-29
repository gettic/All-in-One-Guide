// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 gettic
// The guide's walking map: the ground you can walk on as convex pieces, as few as possible, and how they are joined.
// Usage: ground <continent> <out>. See README.md (0 and 1 = the continents, else an own world of the _Instances file)
#include <bits/stdc++.h>
using namespace std;typedef array<double,3> V3;
const double T=533.333333,O=17066.67;
struct Piece{int tile;vector<int> v;bool water,link;};   // v = numbers of corners
struct Corner{int a,b;double z;};                        // half yards from the tile's corner
struct Tile{int tx,ty;double X,Y;vector<Corner> c;vector<int> p;};
vector<Tile> tiles;vector<Piece> P;vector<vector<int>> adj;
V3 at(int t,int k){auto&q=tiles[t].c[k];return {tiles[t].X-q.a/2.0,tiles[t].Y-q.b/2.0,q.z};}
V3 at(const Piece&p,int k){return at(p.tile,p.v[k]);}
double away(double x,double y,const Piece&p){int m=p.v.size();double b=1e9;bool in=true;int sg=0;for(int k=0;k<m;k++){V3 u=at(p,k),v=at(p,(k+1)%m);double dx=v[0]-u[0],dy=v[1]-u[1],l=dx*dx+dy*dy,t=l>0?max(0.,min(1.,((x-u[0])*dx+(y-u[1])*dy)/l)):0;b=min(b,hypot(u[0]+t*dx-x,u[1]+t*dy-y));double c=dx*(y-u[1])-dy*(x-u[0]);int s=c>1e-6?1:c<-1e-6?-1:0;if(s){if(sg&&s!=sg)in=false;sg=s;}}return in?0:b;}
double high(double x,double y,const Piece&p){double s=0,w=0;for(size_t k=0;k<p.v.size();k++){V3 q=at(p,k);double d=1/(.01+(q[0]-x)*(q[0]-x)+(q[1]-y)*(q[1]-y));s+=d*q[2];w+=d;}return s/w;}
struct Join{int a,b;V3 u,v;};vector<Join> J;   // joined without a common edge: at the border of two tiles, or by a link
// The lifts of the Undercity, from the landing above into the shaft and down (the walking map has no moving things).
const vector<vector<V3>> LIFTS={{{1556,240,55.5},{1546,240,-41.5}},{{1596,281,55.5},{1596,290,-41.5}},{{1596,199,55.5},{1596,190,-41.5}}};
int64_t cell(double x,double y){return (int64_t)floor((x+20000)/8)*100000+(int64_t)floor((y+20000)/8);}
int main(int ac,char**av){int C=atoi(av[1]);const char*nd=getenv("NAV");string dir=string(nd?nd:"ForeverDB_Nav")+"/ForeverDB_Nav_";
 {int b64[256];const char*B="ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";for(int i=0;i<64;i++)b64[(int)B[i]]=i;const string own=C>1?string(nd?nd:"ForeverDB_Nav")+"_Instances/ForeverDB_Nav_Instances.lua":"",head="ForeverDBNav["+to_string(C)+"] = ";bool mine=C<2;ifstream f(C>1?own:dir+(C==0?"EasternKingdoms":"Kalimdor")+".lua");string l;
  while(getline(f,l)){int tx,ty;if(C>1&&!l.compare(0,13,"ForeverDBNav["))mine=!l.compare(0,head.size(),head);if(!mine)continue;if(l.compare(0,2,"[\"")||sscanf(l.c_str(),"[\"%d_%d\"]",&tx,&ty)!=2)continue;size_t q=l.find("=\"");if(q==string::npos)continue;const char*s=l.c_str()+q+2;auto num=[&](int p,int n){int r=0;for(int k=0;k<n;k++)r+=b64[(int)s[p+k]]<<(6*k);return r;};
   int nv=num(0,3),np=num(3,3),zb=num(6,3)-2048,w=nv>4095?3:2,p=9,t=tiles.size();tiles.push_back({tx,ty,O-ty*T,O-tx*T,{},{}});auto&U=tiles.back();map<array<int,3>,int> same;vector<int> id(nv);
   for(int k=0;k<nv;k++){int a=num(p,2),b=num(p+2,2),z=num(p+4,3);p+=7;auto r=same.emplace(array<int,3>{a,b,z},(int)U.c.size());if(r.second)U.c.push_back({a,b,zb+z/2.0});id[k]=r.first->second;}
   for(int k=0;k<np;k++){int h=b64[(int)s[p++]],m=h/4+3;Piece x{t,{},h%4==2,false};for(int i=0;i<m;i++){int c=id[num(p,w)];p+=w;if(x.v.empty()||x.v.back()!=c)x.v.push_back(c);}while(x.v.size()>1&&x.v[0]==x.v.back())x.v.pop_back();
     if(x.v.size()<3)continue;long s2=0;for(size_t i=0;i<x.v.size();i++){auto&a=U.c[x.v[i]],&b=U.c[x.v[(i+1)%x.v.size()]];s2+=(long)a.a*b.b-(long)a.b*b.a;}if(!s2)continue;if(s2<0)reverse(x.v.begin(),x.v.end());P.push_back(x);}}}
 size_t plain=P.size();
 auto link=[&](const vector<V3>&v){
   for(size_t k=0;k+1<v.size();k++){V3 A=v[k],B=v[k+1];double l=hypot(A[0]-B[0],A[1]-B[1]);if(l>=200||l<.3)continue;int tx=floor((O-A[1])/T),ty=floor((O-A[0])/T),ti=-1;for(size_t i=0;i<tiles.size();i++)if(tiles[i].tx==tx&&tiles[i].ty==ty)ti=i;if(ti<0)continue;
     double nx=-(B[1]-A[1])/l*.8,ny=(B[0]-A[0])/l*.8;Piece x{ti,{},false,true};bool ok=true;for(V3 c:{V3{A[0]+nx,A[1]+ny,A[2]},V3{A[0]-nx,A[1]-ny,A[2]},V3{B[0]-nx,B[1]-ny,B[2]},V3{B[0]+nx,B[1]+ny,B[2]}}){auto&U=tiles[ti];Corner n{(int)lround((U.X-c[0])*2),(int)lround((U.Y-c[1])*2),c[2]};if(n.a<0||n.b<0||n.a>1090||n.b>1090)ok=false;x.v.push_back(U.c.size());U.c.push_back(n);}
     if(!ok)continue;long s2=0;auto&U=tiles[ti];for(int i=0;i<4;i++){auto&a=U.c[x.v[i]],&b=U.c[x.v[(i+1)%4]];s2+=(long)a.a*b.b-(long)a.b*b.a;}if(s2<0)reverse(x.v.begin(),x.v.end());P.push_back(x);}};
 {string t;{ifstream g(C>1?string(nd?nd:"ForeverDB_Nav")+"_Instances/ForeverDB_Nav_Instances.lua":dir+"Links.lua");t.assign((istreambuf_iterator<char>(g)),{});}size_t a=t.find("ForeverDBNav["+to_string(C)+"].links = {");if(a!=string::npos){a=t.find('{',a)+1;size_t e=t.find("\n}",a);
  while(true){size_t x=t.find('{',a);if(x==string::npos||x>e)break;size_t y=t.find('}',x);string u=t.substr(x+1,y-x-1);replace(u.begin(),u.end(),',',' ');stringstream ss(u);vector<V3> v;V3 q;while(ss>>q[0]>>q[1]>>q[2])v.push_back(q);a=y;
   link(v);}}}
 if(!C)for(auto&v:LIFTS)link(v);
 fprintf(stderr,"pieces %zu, links %zu\n",plain,P.size()-plain);
 // ---- joined: by a common edge
 size_t n=P.size();adj.assign(n,{});auto tie=[&](int a,int b){if(find(adj[a].begin(),adj[a].end(),b)==adj[a].end())adj[a].push_back(b),adj[b].push_back(a);};
 typedef pair<int64_t,int> EK;unordered_map<int64_t,vector<pair<int,int>>> edge;edge.reserve(n*3);auto ek=[&](int t,int a,int b){return ((int64_t)t<<40)|((int64_t)min(a,b)<<20)|max(a,b);};
 for(size_t p=0;p<plain;p++)for(size_t k=0;k<P[p].v.size();k++)edge[ek(P[p].tile,P[p].v[k],P[p].v[(k+1)%P[p].v.size()])].push_back({(int)p,(int)k});
 struct Ed{int p;V3 a,b;};unordered_map<int64_t,vector<Ed>> g;vector<Ed> rest;
 for(auto&e:edge){auto&v=e.second;if(v.size()>1)for(size_t k=1;k<v.size();k++)tie(v[0].first,v[k].first);else{auto&p=P[v[0].first];V3 a=at(p,v[0].second),b=at(p,(v[0].second+1)%p.v.size());
   auto on=[&](int k){double r=(O-a[k])/T,s=(O-b[k])/T;return lround(r)==lround(s)&&fabs(r-lround(r))*T<.8&&fabs(s-lround(s))*T<.8;};if(on(0)||on(1)){rest.push_back({v[0].first,a,b});int m=ceil(hypot(a[0]-b[0],a[1]-b[1])/3)+1;int64_t last=-1;for(int i=0;i<=m;i++){auto c=cell(a[0]+(b[0]-a[0])*i/m,a[1]+(b[1]-a[1])*i/m);if(c!=last)g[c].push_back(rest.back());last=c;}}}}
 // ---- over the border of two tiles: the part of the two edges that lies side by side
 {set<array<int,2>> had;for(auto&d:rest){double l=hypot(d.a[0]-d.b[0],d.a[1]-d.b[1]);if(l<.4)continue;double ux=(d.b[0]-d.a[0])/l,uy=(d.b[1]-d.a[1])/l;set<int> seen;int m=ceil(l/3)+1;for(int i=0;i<=m;i++)for(int s=-1;s<=1;s++){auto it=g.find(cell(d.a[0]+ux*l*i/m-uy*s,d.a[1]+uy*l*i/m+ux*s));if(it==g.end())continue;for(auto&q:it->second){if(q.p<=d.p||P[q.p].tile==P[d.p].tile)continue;double qx=q.b[0]-q.a[0],qy=q.b[1]-q.a[1],k=hypot(qx,qy);if(k<.4||fabs(qx*uy-qy*ux)/k>.35)continue;
     double off=fabs((q.a[0]-d.a[0])*uy-(q.a[1]-d.a[1])*ux);if(off>1)continue;double s1=(q.a[0]-d.a[0])*ux+(q.a[1]-d.a[1])*uy,s2=(q.b[0]-d.a[0])*ux+(q.b[1]-d.a[1])*uy,lo=max(0.,min(s1,s2)),hi=min(l,max(s1,s2));if(hi-lo<.4)continue;double mi=(lo+hi)/2,z=d.a[2]+(d.b[2]-d.a[2])*mi/l,z2=q.a[2]+(q.b[2]-q.a[2])*((mi-s1)/(s2-s1));if(fabs(z-z2)>2.6)continue;if(!had.insert({d.p,q.p}).second)continue;
     tie(d.p,q.p);J.push_back({d.p,q.p,{d.a[0]+ux*lo,d.a[1]+uy*lo,z},{d.a[0]+ux*hi,d.a[1]+uy*hi,z}});}}}}
 // ---- inside a tile: a crack no wider than half a yard between two pieces is no wall (walls keep a player's width free on both sides)
 {struct Sd{int p;V3 a,b;};unordered_map<int64_t,vector<Sd>> h;vector<Sd> open;for(auto&e:edge)if(e.second.size()==1){auto v=e.second[0];auto&p=P[v.first];open.push_back({v.first,at(p,v.second),at(p,(v.second+1)%p.v.size())});}
  sort(open.begin(),open.end(),[](const Sd&a,const Sd&b){return a.p!=b.p?a.p<b.p:a.a<b.a;});
  auto walk=[](const Sd&d,auto f){double l=hypot(d.a[0]-d.b[0],d.a[1]-d.b[1]);int m=ceil(l/2)+1;for(int i=0;i<=m;i++)f(d.a[0]+(d.b[0]-d.a[0])*i/m,d.a[1]+(d.b[1]-d.a[1])*i/m);};
  for(auto&d:open){int64_t last=-1;walk(d,[&](double x,double y){auto c=cell(x,y);if(c!=last)h[c].push_back(d);last=c;});}
  set<array<int,2>> had;long made=0;for(auto&d:open){double l=hypot(d.a[0]-d.b[0],d.a[1]-d.b[1]);if(l<1)continue;double ux=(d.b[0]-d.a[0])/l,uy=(d.b[1]-d.a[1])/l;
   walk(d,[&](double x,double y){for(int s=-1;s<=1;s++){auto it=h.find(cell(x-uy*s*.6,y+ux*s*.6));if(it==h.end())continue;for(auto&q:it->second){if(q.p==d.p||P[q.p].tile!=P[d.p].tile||had.count({min(d.p,q.p),max(d.p,q.p)}))continue;
     double qx=q.b[0]-q.a[0],qy=q.b[1]-q.a[1],k=hypot(qx,qy);if(k<1||(qx*ux+qy*uy)/k>-.93)continue; // (they run against each other)
     double s1=(q.a[0]-d.a[0])*ux+(q.a[1]-d.a[1])*uy,s2=(q.b[0]-d.a[0])*ux+(q.b[1]-d.a[1])*uy,lo=max(0.,min(s1,s2)),hi=min(l,max(s1,s2));if(hi-lo<.9)continue;double f=((lo+hi)/2-s1)/(s2-s1);V3 m{d.a[0]+ux*(lo+hi)/2,d.a[1]+uy*(lo+hi)/2,d.a[2]+(d.b[2]-d.a[2])*(lo+hi)/2/l};
     if(hypot(q.a[0]+qx*f-m[0],q.a[1]+qy*f-m[1])>.55||fabs(q.a[2]+(q.b[2]-q.a[2])*f-m[2])>1.2)continue;
     had.insert({min(d.p,q.p),max(d.p,q.p)});if(find(adj[d.p].begin(),adj[d.p].end(),q.p)!=adj[d.p].end())continue;tie(d.p,q.p);made++;J.push_back({d.p,q.p,{d.a[0]+ux*lo,d.a[1]+uy*lo,m[2]},{d.a[0]+ux*hi,d.a[1]+uy*hi,m[2]}});}}});}
  fprintf(stderr,"over cracks %ld\n",made);}
 size_t borders=J.size();
 // ---- links: joined with every piece they lead over
 {unordered_set<int64_t> want;for(size_t p=plain;p<n;p++)for(int k=0;k<4;k++){V3 a=at(P[p],k),b=at(P[p],(k+1)%4);int m=ceil(hypot(a[0]-b[0],a[1]-b[1])/3)+1;for(int i=0;i<=m;i++)for(int s=-1;s<=1;s++)for(int r=-1;r<=1;r++)want.insert(cell(a[0]+(b[0]-a[0])*i/m+s*3,a[1]+(b[1]-a[1])*i/m+r*3));}
  unordered_map<int64_t,vector<int>> near;for(size_t p=0;p<n;p++){double a=1e9,b=-1e9,c=1e9,d=-1e9;for(size_t k=0;k<P[p].v.size();k++){V3 q=at(P[p],k);a=min(a,q[0]);b=max(b,q[0]);c=min(c,q[1]);d=max(d,q[1]);}for(double x=floor((a+20000)/8)*8-20000;x<=b;x+=8)for(double y=floor((c+20000)/8)*8-20000;y<=d;y+=8){auto k=cell(x+1,y+1);if(want.count(k))near[k].push_back(p);}}
  for(size_t p=plain;p<n;p++){V3 c[4];for(int k=0;k<4;k++)c[k]=at(P[p],k);// (its two short sides are the ends)
    int s=hypot(c[0][0]-c[1][0],c[0][1]-c[1][1])<hypot(c[1][0]-c[2][0],c[1][1]-c[2][1])?0:1;V3 a=c[s],b=c[s+1],d=c[(s+2)%4],e=c[(s+3)%4];double L=hypot((a[0]+b[0]-d[0]-e[0])/2,(a[1]+b[1]-d[1]-e[1])/2);int m=ceil(L)+1;set<int> done;
    for(int o=0;o<=m;o++){int i=o&1?m-o/2:o/2;double f=(double)i/m;V3 u,v;for(int k=0;k<3;k++)u[k]=a[k]+(e[k]-a[k])*f,v[k]=b[k]+(d[k]-b[k])*f;double x=(u[0]+v[0])/2,y=(u[1]+v[1])/2,z=u[2];bool end=i==0||i==m;auto it=near.find(cell(x,y));vector<int> l;for(int r=-1;r<=1;r++)for(int q=-1;q<=1;q++){auto it=near.find(cell(x+r*2,y+q*2));if(it!=near.end())for(int w:it->second)l.push_back(w);}
      auto fits=[&](int q){double lo=1e9,hi=-1e9;for(size_t k=0;k<P[q].v.size();k++){double h=at(P[q],k)[2];lo=min(lo,h);hi=max(hi,h);}return z>=lo-2.5&&z<=hi+2.5&&fabs(high(x,y,P[q])-z)<=(end?2.5:1.2);};
      // (an end lies on one piece: the nearest, not also on the one behind a fence)
      double reach=.3;if(end){double b=1.4;for(int q:l)if(q!=(int)p&&q<(int)plain&&fits(q))b=min(b,away(x,y,P[q]));reach=b+.1;}
      for(int q:l){if(q==(int)p||done.count(q)||away(x,y,P[q])>reach)continue;double lo=1e9,hi=-1e9;for(size_t k=0;k<P[q].v.size();k++){double h=at(P[q],k)[2];lo=min(lo,h);hi=max(hi,h);}if(z<lo-2.5||z>hi+2.5||fabs(high(x,y,P[q])-z)>(end?2.5:1.2))continue;done.insert(q);tie(p,q);J.push_back({(int)p,q,u,v});}}}}
 fprintf(stderr,"over borders %zu, by links %zu\n",borders,J.size()-borders);
 // ---- what is kept: ground that somebody stands on and what is joined with it; water up to 400 yards from land
 vector<char> keep(n,0);for(size_t p=0;p<n;p++)keep[p]=!P[p].water;
 {auto mid=[&](int p){V3 s{0,0,0};for(size_t k=0;k<P[p].v.size();k++){V3 q=at(P[p],k);for(int i=0;i<3;i++)s[i]+=q[i]/P[p].v.size();}return s;};typedef pair<double,int> Q;priority_queue<Q,vector<Q>,greater<Q>> h;vector<double> D(n,1e9);for(size_t p=0;p<n;p++)if(!P[p].water)for(int q:adj[p])if(P[q].water&&D[q]>0)D[q]=0,h.push({0,q});while(!h.empty()){auto t=h.top();h.pop();int p=t.second;if(t.first>D[p])continue;keep[p]=1;V3 a=mid(p);for(int q:adj[p])if(P[q].water){V3 b=mid(q);double d=t.first+hypot(a[0]-b[0],a[1]-b[1]);if(d<=400&&d<D[q])D[q]=d,h.push({d,q});}}}
 vector<int> up(n);iota(up.begin(),up.end(),0);function<int(int)> rt=[&](int a){while(up[a]!=a)a=up[a]=up[up[a]];return a;};for(size_t p=0;p<n;p++)if(keep[p])for(int q:adj[p])if(keep[q])up[rt(p)]=rt(q);
 {unordered_map<int64_t,vector<int>> near;for(size_t p=0;p<n;p++)if(keep[p]){double a=1e9,b=-1e9,c=1e9,d=-1e9;for(size_t k=0;k<P[p].v.size();k++){V3 q=at(P[p],k);a=min(a,q[0]);b=max(b,q[0]);c=min(c,q[1]);d=max(d,q[1]);}for(double x=floor((a+20000)/8)*8-20000;x<=b;x+=8)for(double y=floor((c+20000)/8)*8-20000;y<=d;y+=8)near[cell(x+1,y+1)].push_back(p);}
  unordered_map<int,int> good;for(string f:{"spawns","spots"}){ifstream s(f+to_string(C)+".txt");double x,y,z;while(s>>x>>y>>z){int b=-1;double e=1e9;for(int r=-1;r<=1;r++)for(int q=-1;q<=1;q++){auto it=near.find(cell(x+r*3,y+q*3));if(it!=near.end())for(int p:it->second){double d=away(x,y,P[p]);if(d>3)continue;d+=z<9000?1.5*fabs(high(x,y,P[p])-z):0;if(d<e)e=d,b=p;}}if(b>=0)good[rt(b)]+=f=="spots"?5:1;}}
  for(size_t p=0;p<n;p++)if(keep[p]){auto it=good.find(rt(p));if(it==good.end()||it->second<5)keep[p]=0;}}
 {long k=0;for(char c:keep)k+=c;fprintf(stderr,"kept %ld\n",k);}
 // ---- as few pieces as possible: two with a common edge become one when that is convex too
 vector<char> fixed(n,0);for(size_t p=plain;p<n;p++)fixed[p]=1;vector<int> into(n);iota(into.begin(),into.end(),0);function<int(int)> now=[&](int a){while(into[a]!=a)a=into[a]=into[into[a]];return a;};
 {typedef pair<double,int64_t> Q;priority_queue<Q> h;for(auto&e:edge)if(e.second.size()==2&&keep[e.second[0].first]&&keep[e.second[1].first]){int t=e.first>>40,a=(e.first>>20)&0xfffff,b=e.first&0xfffff;V3 u=at(t,a),v=at(t,b);h.push({hypot(u[0]-v[0],u[1]-v[1]),e.first});}
  while(!h.empty()){auto&e=edge[h.top().second];h.pop();int p=now(e[0].first),q=now(e[1].first);if(p==q||P[p].water!=P[q].water)continue;auto&A=P[p].v;auto&B=P[q].v;auto&c=tiles[P[p].tile].c;int na=A.size(),nb=B.size();
   // the common corners must be one run
   unordered_map<int,int> ib;for(int i=0;i<nb;i++)ib[B[i]]=i;int s=-1,len=0;for(int i=0;i<na;i++){auto x=ib.find(A[i]),y=ib.find(A[(i+1)%na]);auto w=ib.find(A[(i+na-1)%na]);bool in=x!=ib.end()&&y!=ib.end()&&(y->second+1)%nb==x->second,bef=x!=ib.end()&&w!=ib.end()&&(x->second+1)%nb==w->second;if(in){len++;if(!bef)s=i;}}
   if(s<0||!len||len>=na||len>=nb)continue;int com=0;for(int x:A)com+=ib.count(x);if(com!=len+1)continue;
   vector<int> R;for(int i=0;i<na-len+1;i++)R.push_back(A[(s+len+i)%na]);int j=ib[A[s]];for(int i=1;i<nb-len;i++)R.push_back(B[(j+i)%nb]);int m=R.size();if(m>40)continue;bool ok=true;int lo=1e9,hi=-1e9,lo2=1e9,hi2=-1e9;
   for(int i=0;i<m&&ok;i++){auto&x=c[R[i]],&y=c[R[(i+1)%m]],&z=c[R[(i+2)%m]];long k=(long)(y.a-x.a)*(z.b-y.b)-(long)(y.b-x.b)*(z.a-y.a);if(k<0)ok=false;if(k==0&&(long)(y.a-x.a)*(z.a-y.a)+(long)(y.b-x.b)*(z.b-y.b)<0)ok=false;lo=min(lo,x.a);hi=max(hi,x.a);lo2=min(lo2,x.b);hi2=max(hi2,x.b);}
   if(!ok||hi-lo>300||hi2-lo2>300)continue;P[p].v=R;into[q]=p;}}
 // ---- corners in the middle of a straight edge on both its sides go
 vector<int> out;for(size_t p=0;p<n;p++)if(keep[p]&&now(p)==(int)p)out.push_back(p);
 {unordered_map<int64_t,int> bent;for(int p:out){auto&v=P[p].v;auto&c=tiles[P[p].tile].c;int m=v.size();for(int i=0;i<m;i++){auto&x=c[v[(i+m-1)%m]],&y=c[v[i]],&z=c[v[(i+1)%m]];if((long)(y.a-x.a)*(z.b-y.b)-(long)(y.b-x.b)*(z.a-y.a)!=0)bent[(int64_t)P[p].tile<<32|v[i]]=1;}}
  // (a straight one that ends in a corner of a third piece must stay there: it is bent for that one)
  for(int p:out){vector<int> r;for(int x:P[p].v)if(bent.count((int64_t)P[p].tile<<32|x))r.push_back(x);if(r.size()>=3)P[p].v=r;}}
 long nv=0;for(int p:out)nv+=P[p].v.size();fprintf(stderr,"pieces now %zu, corners each %.1f\n",out.size(),(double)nv/out.size());
 // ---- which pieces lie under other ground (a town below, a cave, a ground floor)?
 vector<char> under(n,0);{unordered_map<int64_t,vector<int>> near;for(int p:out){double a=1e9,b=-1e9,c=1e9,d=-1e9;for(size_t k=0;k<P[p].v.size();k++){V3 q=at(P[p],k);a=min(a,q[0]);b=max(b,q[0]);c=min(c,q[1]);d=max(d,q[1]);}for(double x=floor((a+20000)/8)*8-20000;x<=b;x+=8)for(double y=floor((c+20000)/8)*8-20000;y<=d;y+=8)near[cell(x+1,y+1)].push_back(p);}
  for(int p:out){V3 m{0,0,0};int k=P[p].v.size();for(int i=0;i<k;i++){V3 q=at(P[p],i);for(int j=0;j<3;j++)m[j]+=q[j]/k;}for(int q:near[cell(m[0],m[1])])if(q!=p&&!P[q].link&&away(m[0],m[1],P[q])<.01&&high(m[0],m[1],P[q])>m[2]+4){under[p]=1;break;}}
  long k=0;for(char c:under)k+=c;fprintf(stderr,"under other ground %ld\n",k);}
 // ---- written: per tile its pieces, those under other ground first, those next to each other after each other
 auto num=[](string&s,int v,int w){string r;for(int k=0;k<w;k++){int d=v%90;v/=90;r+=(char)(d+35>=92?d+36:d+35);}if(v)fprintf(stderr,"too large\n"),exit(1);s+=r;};
 for(int p:out)tiles[P[p].tile].p.push_back(p);vector<int> number(n,-1);
 map<int,vector<array<int,2>>> dummy;vector<string> text(tiles.size());
 for(size_t t=0;t<tiles.size();t++){auto&U=tiles[t];if(U.p.empty())continue;unordered_map<int,vector<int>> of;for(int p:U.p)for(int x:P[p].v)of[x].push_back(p);vector<int> ord;for(int low=1;low>=0;low--)for(int s:U.p){if(number[s]>=0||under[s]!=low)continue;deque<int> q{s};number[s]=ord.size();ord.push_back(s);while(!q.empty()){int p=q.back();q.pop_back();for(int x:P[p].v)for(int o:of[x])if(number[o]<0&&under[o]==low){number[o]=ord.size();ord.push_back(o);q.push_back(o);}}}
  U.p=ord;unordered_map<int,int> had;string&s=text[t];int la=0,lb=0;auto go=[&](int v,int&l){int d=v-l+44;if(d>=0&&d<89)num(s,d,1);else num(s,89,1),num(s,v,2);l=v;};for(int p:ord){auto v=P[p].v;num(s,v.size()*2+(P[p].water?1:0),1);for(int x:v){auto it=had.find(x);if(it==had.end()){int k=had.size();had[x]=k;num(s,0,1);go(U.c[x].a,la);go(U.c[x].b,lb);}else{int b=had.size()-it->second;if(b<89)num(s,b,1);else{num(s,89,1);num(s,b-89,2);}}}}s+=' ';}
 unordered_map<int64_t,int> tn;for(size_t t=0;t<tiles.size();t++)tn[tiles[t].tx*1000+tiles[t].ty]=t;long nj=0;
 for(auto&j:J){if(!keep[j.a]||!keep[j.b])continue;int a=now(j.a),b=now(j.b);for(int side=0;side<2;side++,swap(a,b)){auto&A=tiles[P[a].tile],&B=tiles[P[b].tile];int dx=B.tx-A.tx+1,dy=B.ty-A.ty+1;if(dx<0||dx>2||dy<0||dy>2)continue;string&s=text[P[a].tile];num(s,number[a],2);num(s,dx*3+dy,1);num(s,number[b],2);for(V3&q:{ref(j.u),ref(j.v)}){num(s,max(0L,lround((A.X-q[0])*2)+10),2);num(s,max(0L,lround((A.Y-q[1])*2)+10),2);}nj++;}}
 if(getenv("HEIGHTS")){ofstream h(getenv("HEIGHTS"));for(auto&U:tiles)for(size_t k=0;k<U.p.size();k++){h<<U.tx<<" "<<U.ty<<" "<<k+1;for(int x:P[U.p[k]].v)h<<" "<<U.c[x].z;h<<"\n";}}   // (for the tests)
 ofstream o(av[2]);o<<"-- SPDX-License-Identifier: GPL-3.0-or-later\n-- Copyright (C) 2026 gettic\n-- The ground you can walk on, for Engine\\Round.lua (which tells how to read it). Made by tools/net.\nlocal _, ns = ...\nlocal A = ns.Round.Add\n";size_t sum=0,big=0;for(size_t t=0;t<tiles.size();t++)if(!text[t].empty()){o<<"A("<<C<<","<<tiles[t].tx<<","<<tiles[t].ty<<",\"";for(char c:text[t]){if(c=='"')o<<"\\\"";else o<<c;}int low=0;for(int p:tiles[t].p)low+=under[p];o<<"\""<<(low?","+to_string(low):"")<<")\n";sum+=text[t].size();big=max(big,tiles[t].p.size());}
 // ---- places of the routes with ground over or under them: the piece somebody stands on there
 {unordered_map<int64_t,vector<int>> near;for(int p:out){double a=1e9,b=-1e9,c=1e9,d=-1e9;for(size_t k=0;k<P[p].v.size();k++){V3 q=at(P[p],k);a=min(a,q[0]);b=max(b,q[0]);c=min(c,q[1]);d=max(d,q[1]);}for(double x=floor((a+20000)/8)*8-20000;x<=b;x+=8)for(double y=floor((c+20000)/8)*8-20000;y<=d;y+=8)near[cell(x+1,y+1)].push_back(p);}
  unordered_map<int64_t,vector<V3>> who;{ifstream s("spawns"+to_string(C)+".txt");V3 q;while(s>>q[0]>>q[1]>>q[2])who[cell(q[0],q[1])].push_back(q);}
  ifstream s("goals"+to_string(C)+".txt");double x,y;int all=0,many=0,sure=0,edge=0;o<<"local F = ns.Round.Floor\n";
  double gz;while(s>>x>>y>>gz){all++;vector<pair<double,int>> l;for(int r=-1;r<=1;r++)for(int q=-1;q<=1;q++){auto it=near.find(cell(x+r*8,y+q*8));if(it!=near.end())for(int p:it->second)if(away(x,y,P[p])<1.5&&!P[p].link){pair<double,int> e{high(x,y,P[p]),p};if(find(l.begin(),l.end(),e)==l.end())l.push_back(e);}}
   sort(l.begin(),l.end());
   // (somebody at the edge of a floor, where the ground of it doesn't quite reach: not the floor under or over it)
   if(gz<9000&&none_of(l.begin(),l.end(),[&](auto&q){return fabs(q.first-gz)<4;})){int b=-1;double e=1e9;for(int r=-1;r<=1;r++)for(int q=-1;q<=1;q++){auto it=near.find(cell(x+r*8,y+q*8));if(it!=near.end())for(int p:it->second)if(!P[p].link&&!P[p].water){double d=away(x,y,P[p]),f=fabs(high(x,y,P[p])-gz);if(d<7&&f<2&&d+f<e)e=d+f,b=p;}}
    if(b>=0&&!l.empty()){edge++;char t[99];snprintf(t,99,"F(%d,%.0f,%.0f,%d,%d,%d)\n",C,x,y,tiles[P[b].tile].tx,tiles[P[b].tile].ty,number[b]+1);o<<t;fprintf(stderr,"edge of a floor: %.0f %.0f %.1f, under or over it %.1f\n",x,y,gz,l[0].first);continue;}}
   if(l.empty()||l.back().first-l[0].first<3)continue;many++;double d=25;vector<V3> w;for(int r=-1;r<=1;r++)for(int q=-1;q<=1;q++){auto it=who.find(cell(x+r*8,y+q*8));if(it!=who.end())for(V3&v:it->second){double e=pow(v[0]-x,2)+pow(v[1]-y,2);if(e<27){w.push_back(v);d=min(d,e);}}}
   // (people one over the other: not known which one is meant)
   if(gz<9000)w={{x,y,gz}},d=0;double lo=1e9,hi=-1e9;for(V3&v:w)if(pow(v[0]-x,2)+pow(v[1]-y,2)<=pow(sqrt(d)+1.5,2))lo=min(lo,v[2]),hi=max(hi,v[2]);if(hi<lo||hi-lo>3)continue;double z=(lo+hi)/2;int b=-1;double e=1e9;for(auto&q:l){double f=fabs(q.first-z)+away(x,y,P[q.second])*2;if(f<e)e=f,b=q.second;}if(e>4)continue;sure++;
   char t[99];snprintf(t,99,"F(%d,%.0f,%.0f,%d,%d,%d)\n",C,x,y,tiles[P[b].tile].tx,tiles[P[b].tile].ty,number[b]+1);o<<t;}
  fprintf(stderr,"places %d, with several floors %d, floor known %d, at the edge of one %d\n",all,many,sure,edge);}
 fprintf(stderr,"joins written %ld, letters %zu, most pieces in a tile %zu\n",nj,sum,big);}
