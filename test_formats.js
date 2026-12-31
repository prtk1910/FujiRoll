const assert=require('node:assert/strict')
const js=require('node:fs').readFileSync('index.html','utf8').split('<script>')[1].split('</script>')[0]
const controls={format:{},formats:{}}
const document={getElementById:id=>controls[id]}
eval(js.slice(0,js.indexOf("$('format').onchange"))+`
const jpg='20260101_DSCF0001_JPG.jpg',raf='20260101_DSCF0001_RAF.raf'
catalog=[jpg,raf,'20260102_DSCF0002_JPG.jpg']
for(const [value,count] of [['jpg',2],['raf',1],['both',1]]){
 controls.format.value=value
 filterFormats()
 assert.equal(files.length,count)
}
chosen.add(jpg)
assert.deepEqual(selection(),[jpg,raf])
saved=[jpg]
assert.deepEqual(selection(),[raf])
saved.push(raf)
assert(complete(jpg))
`)
console.log('Format tests passed')
