const { test } = require('node:test');
const assert = require('node:assert/strict');
const vm = require('node:vm');
const demo = require('../workflows/channel-components-demo.json');
const graph = require('../workflows/hvac-p2.3-sanitized.json');
function run(name) {
  const code = demo.nodes.find(n => n.name === name).parameters.jsCode;
  return JSON.parse(JSON.stringify(vm.runInNewContext('(function(){' + code + '})()', {}, {timeout: 1000}))).map(n => n.json);
}
test('Form service normalized and complete input accepted', () => {
  const [a] = run('Form validation extract');
  assert.equal(a.service, 'klimatyzacja');
  assert.equal(a.valid, true);
});
test('Incomplete form rejected', () => {
  assert.equal(run('Form validation extract')[1].valid, false);
});
test('Unknown service rejected', () => {
  assert.equal(run('Form validation extract')[2].valid, false);
});
test('Chat contact collected locally and handoff retained', () => {
  const [a] = run('Chat privacy and contact extract');
  assert.equal(a.local_contact_found, true);
  assert.equal(a.local_handoff_required, true);
});
test('Chat synthetic email and known name not present in cloud example', () => {
  const [a] = run('Chat privacy and contact extract');
  assert.match(a.cloud_safe.current_message, /\[EMAIL\]/);
  assert.match(a.cloud_safe.current_message, /\[NAME\]/);
  assert.doesNotMatch(JSON.stringify(a.cloud_safe), /person@example\.test|Demo Person/i);
  assert.ok(a.cloud_safe.state.collected_fields.includes('email'));
});
test('Email envelope normalized and reference extracted', () => {
  const [a] = run('Email envelope and matching extract');
  assert.equal(a.sender, 'person@example.test');
  assert.equal(a.subject_id, 'HVAC-20260101-120000');
});
test('Email distinguishes zero, single and multiple mock matches', () => {
  assert.deepEqual(run('Email envelope and matching extract')[0].match_counts, [0,1,2]);
});
test('Runnable sample is manual and has only code nodes', () => {
  assert.equal(demo.active, false);
  assert.equal(demo.nodes.length, 4);
  for (const n of demo.nodes) {
    assert.ok(!n.credentials);
    assert.ok(['n8n-nodes-base.manualTrigger','n8n-nodes-base.code'].includes(n.type));
  }
});
test('Architecture snapshot has 250 disabled nodes and 314 valid edges', () => {
  assert.equal(graph.active, false);
  assert.equal(graph.nodes.length, 250);
  const names = new Set(graph.nodes.map(n => n.name));
  let count = 0;
  for (const node of graph.nodes) {
    assert.equal(node.disabled, true);
    assert.ok(!node.credentials && !node.webhookId);
    assert.deepEqual(Object.keys(node.parameters), node.type.endsWith('stickyNote') ? ['content'] : []);
  }
  for(const [name, outputs] of Object.entries(graph.connections)){
    assert.ok(names.has(name));
    for(const slot of outputs.main) for(const edge of slot || []){
      assert.ok(names.has(edge.node)); count++;
    }
  }
  assert.equal(count,314);
});
