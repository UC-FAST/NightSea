import localUnitTest from './LocalUnit.test';
import continuationMatcherTest from './ContinuationMatcher.test';

export default function testsuite() {
  localUnitTest();
  continuationMatcherTest();
}