// À coller dans la console du navigateur, sur une page https://www.wowhead.com/forever/... (même site que les pages lues).
// Lit la liste d'objets d'une zone (page zone=<id>), garde les herbes (type -3) et les gisements (type -4),
// lit g_mapperData de chacun et télécharge wowhead_zone_<id>_mapperdata.json.
// Sur une page de zone, l'identifiant est lu dans l'adresse ; sinon changer ZONE_ID ci-dessous (Mount Hyjal = 616).
(async () => {
  const ZONE_ID = (location.pathname.match(/zone=(\d+)/) || [, "616"])[1];
  const sleep = ms => new Promise(r => setTimeout(r, ms));

  function matchEnd(text, start, open, close) {
    let depth = 0, inStr = false, esc = false;
    for (let i = start; i < text.length; i++) {
      const c = text[i];
      if (inStr) { if (esc) esc = false; else if (c === "\\") esc = true; else if (c === '"') inStr = false; continue; }
      if (c === '"') inStr = true;
      else if (c === open) depth++;
      else if (c === close && --depth === 0) return i;
    }
    return -1;
  }

  const zoneHtml = await (await fetch(`/forever/zone=${ZONE_ID}`, {credentials: "same-origin"})).text();
  const marker = zoneHtml.indexOf("template: 'object'");
  if (marker < 0) { console.error("Liste d'objets introuvable sur la page de la zone", ZONE_ID); return; }
  const arrStart = zoneHtml.indexOf("[", zoneHtml.indexOf("data:", marker));
  const arrEnd = matchEnd(zoneHtml, arrStart, "[", "]");
  const objects = new Function("return (" + zoneHtml.slice(arrStart, arrEnd + 1) + ")")();
  const wanted = objects.filter(o => o.type === -3 || o.type === -4);
  console.log(`${objects.length} objets dans la zone ${ZONE_ID}, ${wanted.length} herbes ou gisements :`);
  console.table(wanted.map(o => ({id: o.id, nom: o.name, type: o.type === -3 ? "herbe" : "gisement"})));

  const out = {source: "Wowhead Forever zone listing and g_mapperData", zone: Number(ZONE_ID), objects: {}};
  const rows = [];
  for (const o of wanted) {
    try {
      const res = await fetch(`/forever/object=${o.id}`, {credentials: "same-origin"});
      const html = await res.text();
      const title = (html.match(/<title>([^<]*)<\/title>/) || [, "?"])[1];
      const at = html.indexOf("g_mapperData");
      let data = null;
      if (at >= 0) {
        const start = html.indexOf("{", html.indexOf("=", at));
        const end = matchEnd(html, start, "{", "}");
        if (end > 0) data = new Function("return (" + html.slice(start, end + 1) + ")")();
      }
      const key = out.objects[o.name] ? `${o.name} #${o.id}` : o.name;
      out.objects[key] = {id: o.id, type: o.type, title, data};
      const n = data ? Object.values(data).reduce((a, z) => a + z.reduce((b, e) => b + e.coords.length, 0), 0) : 0;
      rows.push({nom: key, id: o.id, titre: title.slice(0, 40), http: res.status, zones: data ? Object.keys(data).length : 0, points: n});
    } catch (e) {
      rows.push({nom: o.name, id: o.id, titre: "ERREUR " + e, http: 0, zones: 0, points: 0});
    }
    await sleep(1500);
  }
  console.table(rows);
  const blob = new Blob([JSON.stringify(out)], {type: "application/json"});
  const a = document.createElement("a");
  a.href = URL.createObjectURL(blob);
  a.download = `wowhead_zone_${ZONE_ID}_mapperdata.json`;
  a.click();
})();
