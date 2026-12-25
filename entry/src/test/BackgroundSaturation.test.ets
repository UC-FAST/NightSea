import { describe, expect, it } from '@ohos/hypium';
import { BACKGROUND_COVER_SATURATION, saturationColorMatrix } from '../main/ets/common/BackgroundSaturation';

const EPSILON: number = 0.000001;

function expectArrayClose(actual: Array<number>, expected: Array<number>): void {
  expect(actual.length).assertEqual(expected.length);
  for (let i = 0; i < expected.length; i++) {
    expect(Math.abs(actual[i] - expected[i]) < EPSILON).assertTrue();
  }
}

function rowSum(matrix: Array<number>, row: number): number {
  const base: number = row * 5;
  return matrix[base] + matrix[base + 1] + matrix[base + 2];
}

export default function backgroundSaturationTest() {
  describe('background_saturation', () => {
    it('saturation_1_is_identity', 0, () => {
      expectArrayClose(saturationColorMatrix(1), [
        1, 0, 0, 0, 0,
        0, 1, 0, 0, 0,
        0, 0, 1, 0, 0,
        0, 0, 0, 1, 0
      ]);
    });

    it('saturation_0_is_grayscale', 0, () => {
      const matrix: Array<number> = saturationColorMatrix(0);
      const expectedRow: Array<number> = [0.2126, 0.7152, 0.0722, 0, 0];
      expectArrayClose(matrix.slice(0, 5), expectedRow);
      expectArrayClose(matrix.slice(5, 10), expectedRow);
      expectArrayClose(matrix.slice(10, 15), expectedRow);
      expectArrayClose(matrix.slice(15, 20), [0, 0, 0, 1, 0]);
      expect(Math.abs(rowSum(matrix, 0) - 1) < EPSILON).assertTrue();
      expect(Math.abs(rowSum(matrix, 1) - 1) < EPSILON).assertTrue();
      expect(Math.abs(rowSum(matrix, 2) - 1) < EPSILON).assertTrue();
    });

    it('saturation_half_matches_luma_preserving_matrix', 0, () => {
      expectArrayClose(saturationColorMatrix(0.5), [
        0.6063, 0.3576, 0.0361, 0, 0,
        0.1063, 0.8576, 0.0361, 0, 0,
        0.1063, 0.3576, 0.5361, 0, 0,
        0, 0, 0, 1, 0
      ]);
    });

    it('shared_saturation_is_three_quarters_and_luma_preserving', 0, () => {
      expect(BACKGROUND_COVER_SATURATION).assertEqual(0.75);
      expectArrayClose(saturationColorMatrix(BACKGROUND_COVER_SATURATION), [
        0.80315, 0.1788, 0.01805, 0, 0,
        0.05315, 0.9288, 0.01805, 0, 0,
        0.05315, 0.1788, 0.76805, 0, 0,
        0, 0, 0, 1, 0
      ]);
    });

    it('clamps_invalid_saturation', 0, () => {
      expectArrayClose(saturationColorMatrix(-0.5), saturationColorMatrix(0));
      expectArrayClose(saturationColorMatrix(2), saturationColorMatrix(1));
      expectArrayClose(saturationColorMatrix(Number.NaN), saturationColorMatrix(1));
    });

    it('matrices_have_20_elements_and_normalized_rows', 0, () => {
      const levels: Array<number> = [0, 0.25, 0.5, 0.75, 1];
      for (let i = 0; i < levels.length; i++) {
        const matrix: Array<number> = saturationColorMatrix(levels[i]);
        expect(matrix.length).assertEqual(20);
        expect(Math.abs(rowSum(matrix, 0) - 1) < EPSILON).assertTrue();
        expect(Math.abs(rowSum(matrix, 1) - 1) < EPSILON).assertTrue();
        expect(Math.abs(rowSum(matrix, 2) - 1) < EPSILON).assertTrue();
        expectArrayClose(matrix.slice(15, 20), [0, 0, 0, 1, 0]);
      }
    });
  });
}
