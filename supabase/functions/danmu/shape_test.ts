import { test } from "node:test";
import { fileName, lines, tries } from "./shape.ts";

const same = (a: unknown, b: unknown) => {
  if (JSON.stringify(a) !== JSON.stringify(b)) throw new Error(`${JSON.stringify(a)} is not ${JSON.stringify(b)}`);
};

test("names a file the way danmu_api reads it", () => {
  same(fileName("斗破苍穹", "2017", 5, 12), "斗破苍穹 (2017) S05E12");
  same(fileName("Dr. Who/@qq", "", 1, 3), "Dr Who qq S01E03");
  same(fileName("斗罗大陆Ⅱ绝世唐门", "2023", 1, 20), "斗罗大陆2绝世唐门 (2023) S01E20");
  same(fileName("流浪地球", "2019"), "流浪地球 (2019)");
});

test("later seasons go by their own year and name", () => {
  const t = { name: "斗破苍穹", first_air_date: "2017-01-07", seasons: [{ season_number: 2, name: "第 2 季", air_date: "2018-03-01" }, { season_number: 5, name: "斗破苍穹 年番", air_date: "2022-07-31" }] };
  same(tries(t, 1, 3), ["斗破苍穹 (2017) S01E03"]);
  same(tries(t, 2, 3), ["斗破苍穹 (2018) S02E03"]);
  same(tries(t, 5, 12), ["斗破苍穹 (2022) S05E12", "斗破苍穹 年番 (2022) S01E12"]);
  same(tries({ title: "流浪地球", release_date: "2019-02-05" }), ["流浪地球 (2019)"]);
});

test("likes are cut off", () => same(lines([{ p: "1,1,1", m: "好美啊她 \uFE0F♡127" }, { p: "2,1,1", m: "我爱♡你" }]), [[1, 1, "好美啊她"], [2, 1, "我爱♡你"]]));

test("keeps readable comments in order", () => {
  same(lines([{ p: "9.5,1,255,[qq]", m: " 前方 \n高能 " }, { p: "1,5,16777215,[qq]", m: "来了" }, { p: "2,1,0", m: " " }, { p: "x", m: "坏" }, { p: "3,1,255", m: "长".repeat(61) }]), [[1, 16777215, "来了"], [9.5, 255, "前方 高能"]]);
  const many = lines(Array.from({ length: 9000 }, (_, i) => ({ p: `${i},1,255`, m: "哈" })));
  same([many.length, many[0][0], many[3999][0]], [4000, 0, 8997]);
});
