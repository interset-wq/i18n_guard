// 中文注释应被忽略。
/* 多行中文注释也应被忽略。 */
const plain = 'frontend hardcoded 中文';
const doubleQuoted = "双引号中文";
const template = `模板中文 ${plain}`;
const escaped = '\u4e2d\u6587';
const allowed = '已取消克隆';
const ignoredRegex = /['"]中文[\u4e00-\u9fff]/;
const normal = 'plain English';
