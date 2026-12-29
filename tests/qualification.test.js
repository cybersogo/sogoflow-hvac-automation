const { test } = require('node:test');
const assert = require('node:assert/strict');
const vm = require('node:vm');
const workflow = require('../workflows/service-qualification.json');
const fixtures = require('./qualification-fixtures.json');
const code = workflow.nodes.find(n => n.name === 'Evaluate Eligibility').parameters.jsCode;
for (const fixture of fixtures) {
  test(fixture.label, () => {
    const result = vm.runInNewContext('(function(){' + code + '})()', {
      $input: { all: () => [{ json: fixture.input }] }
    }, { timeout: 1000 });
    assert.deepEqual(JSON.parse(JSON.stringify(result)), [{ json: fixture.expected, pairedItem: { item: 0 } }]);
  });
}
test('Workflow is inactive, manual and credential-free', () => {
  assert.equal(workflow.active, false);
  assert.equal(workflow.nodes.length, 3);
  assert.equal(workflow.nodes[0].type, 'n8n-nodes-base.manualTrigger');
  for (const n of workflow.nodes) {
    assert.ok(!n.credentials);
    assert.ok(['n8n-nodes-base.manualTrigger', 'n8n-nodes-base.code'].includes(n.type));
  }
});
