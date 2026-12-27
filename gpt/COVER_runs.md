# 独立宿主执行账本

按 .ci/results 中已完成的运行生成。系统列来自请求，存在检查报告时再核对实际运行时。通过数和失败数只合计有 DONE 的断言。缺少报告、超时或其他步骤出错时，整轮状态以 CI 为准。缺失列来自构建检查。NULL 是共享库两个配置合计的未导出数据项。索引列按 342 的 F/A/D Swift 名称及实现逐项对照 cover01，未请求索引的轮次以横线标记。

## 运行

|请求|提交|运行号|系统|CI|通过 / 失败|缺失|NULL|索引|宿主及通过数|
|---|---|---|---|---|---|---|---|---|---|
|cover01|782d629|52155853981|16.4|失败|86 / 2|0|304|相同|layout16 3、library16 13、repr16 27、spacefield 5、spacegraph 3、style16 11、**space16 失败**|
|cover02|782d629|52155935973|16.2|失败|120 / 3|0|304|—|containerrows 8、containervalues 6、modifiers 5、onchange17 27、relativeframe 8、scroll 14、sectionmenu 4、tabs 6、tabstyle 14、targets 2、toolbar 2、**search16 失败**|
|cover03|b37982f|52156342412|16.4|失败|—|—|—|—|没有完成记录|
|cover04|2dc0ee1|52156608258|16.4|通过|80 / 0|0|304|—|coverenv 5、coverink 45、covermotion 30|
|cover05|a042fbe|52156996276|16.1|失败|—|—|—|—|没有完成记录|
|cover06|2fba05e|52157250055|16.1|通过|250 / 0|0|304|—|coverenv 5、coverink 45、coverinput 55、coverkeys 5、covermotion 30、covernav 50、covertext 60|
|cover07|2fba05e|52157268263|16.4|失败|68 / 2|0|304|—|border 10、gesturelocation 7、listspacing 5、spacegraph 3、spaceshelf 5、ui342 14、**space16 失败**|
|cover08|fe3846b|52157977210|16.2|失败|155 / 10|0|304|—|coverbridge 45、covermap 5、repr16 27、search16 27、style16 11、**covergraph 失败**|
|cover09|2c1939a|52158288132|16.4|失败|345 / 10|0|304|相同|coverbridge 45、coverenv 5、coverink 45、coverinput 55、coverkeys 5、covermap 5、covermotion 30、covernav 50、covertext 60、coverwindow 5、**covergraph 失败**|
|cover10|b1696bc|52158816629|16.1|失败|350 / 10|0|304|相同|coverbridge 45、coverclient 5、coverenv 5、coverink 45、coverinput 55、coverkeys 5、covermap 5、covermotion 30、covernav 50、covertext 60、coverwindow 5、**covergraph 失败**|
|cover11|01d519e|52158943230|16.4|失败|449 / 1|0|304|相同|分组见下表|
|cover12|0c38a1c|52159664941|16.2|失败|355 / 17|0|304|相同|coverbridge 45、coverenv 5、coverfind 6、coverink 45、coverinput 55、coverkeys 5、covermap 5、covermotion 30、covernav 50、covertext 60、**covergraph 失败**、**covernative 失败**|
|cover13|43e3ea5|52160104707|16.1|通过|455 / 0|0|304|相同|分组见下表|
|cover14|4f66977|52161038391|16.4|失败|425 / 17|0|304|相同|coverbridge 45、coverclient 5、coverenv 5、coverfind 6、coverink 45、coverinput 55、coverkeys 5、covermap 5、covermotion 30、covernav 50、coverstate 60、covertext 60、coverwindow 5、**covergraph 失败**、**covernative 失败**|
|cover15|3dd1257|52161769002|16.2|通过|455 / 0|0|304|相同|分组见下表|
|cover16|3c9085a|52162828443|16.2|失败|429 / 1|0|304|相同|coverbridge 45、coverclient 5、coverenv 5、coverfind 7、covergraph 65、coverink 45、coverkeys 5、covermap 5、covermotion 30、covernative 7、covernav 50、coverpopup 10、coverstate 60、covertext 60、coverwindow 5、**coverinput 失败**|
|cover17|3c9085a|52162988152|16.1|通过|459 / 0|0|304|相同|coverbridge 45、coverclient 5、coverenv 5、coverfind 7、covergraph 65、coverink 45、coverinput 55、coverkeys 5、covermap 5、covermotion 30、covernative 7、covernav 50、coverpopup 10、coverstate 60、covertext 60、coverwindow 5|
|cover18|a03c9ad|52164474360|16.4|通过|459 / 0|0|304|相同|coverbridge 45、coverclient 5、coverenv 5、coverfind 7、covergraph 65、coverink 45、coverinput 55、coverkeys 5、covermap 5、covermotion 30、covernative 7、covernav 50、coverpopup 10、coverstate 60、covertext 60、coverwindow 5|
|cover19|4af28d4|52166243594|16.4|通过|147 / 0|0|304|相同|分组见下表|
|cover20|57a4535|52166415467|16.2|通过|180 / 0|0|304|相同|coverbridge 45、coverfield 10、covergraph 65、coverinput 55、covermap 5|

## 既有独立分组

|请求|提交|运行号|系统|组|检查|宿主及通过数|
|---|---|---|---|---|---|---|
|cover11|01d519e|52158943230|16.4|views|待核对|repr16 27、search16 27、**style16 失败**|
|cover11|01d519e|52158943230|16.4|search|通过|searchpresentation 17|
|cover11|01d519e|52158943230|16.4|layout|通过|layout16 3|
|cover11|01d519e|52158943230|16.4|os|通过|activity16 7、arc16 3、bounce16 11、early16 4、library16 13、os16intents 10、os16ui 8、sweep16 24|
|cover11|01d519e|52158943230|16.4|profile|通过|objc342 19、std342 12、ui342 14、vision342 9|
|cover11|01d519e|52158943230|16.4|h|通过|codexfocus 46、obsonce 65、onchange17 27|
|cover11|01d519e|52158943230|16.4|g|通过|listspacing 5、logtag 9、obspressure 9、push 66、sectionmenu 4、tabdescriptor 5|
|cover13|43e3ea5|52160104707|16.1|views|通过|repr16 27、search16 27、style16 11|
|cover13|43e3ea5|52160104707|16.1|search|通过|searchpresentation 17|
|cover13|43e3ea5|52160104707|16.1|layout|通过|layout16 3|
|cover13|43e3ea5|52160104707|16.1|os|通过|activity16 7、arc16 3、bounce16 11、early16 4、library16 13、os16intents 10、os16ui 8、sweep16 24|
|cover13|43e3ea5|52160104707|16.1|profile|通过|objc342 19、std342 12、ui342 14、vision342 9|
|cover13|43e3ea5|52160104707|16.1|h|通过|codexfocus 46、obsonce 65、onchange17 27|
|cover13|43e3ea5|52160104707|16.1|g|通过|listspacing 5、logtag 9、obspressure 9、push 66、sectionmenu 4、tabdescriptor 5|
|cover15|3dd1257|52161769002|16.2|views|通过|repr16 27、search16 27、style16 11|
|cover15|3dd1257|52161769002|16.2|search|通过|searchpresentation 17|
|cover15|3dd1257|52161769002|16.2|layout|通过|layout16 3|
|cover15|3dd1257|52161769002|16.2|os|通过|activity16 7、arc16 3、bounce16 11、early16 4、library16 13、os16intents 10、os16ui 8、sweep16 24|
|cover15|3dd1257|52161769002|16.2|profile|通过|objc342 19、std342 12、ui342 14、vision342 9|
|cover15|3dd1257|52161769002|16.2|h|通过|codexfocus 46、obsonce 65、onchange17 27|
|cover15|3dd1257|52161769002|16.2|g|通过|listspacing 5、logtag 9、obspressure 9、push 66、sectionmenu 4、tabdescriptor 5|
|cover19|4af28d4|52166243594|16.4|views|通过|repr16 27、search16 27、style16 11|
|cover19|4af28d4|52166243594|16.4|audit|通过|repr16 27、search16 27、searchpresentation 17、style16 11|

## 同源构建的全部模拟器导出对照

|运行号|库|去掉本次测试源|当前|移除|增加|
|---|---|---|---|---|---|
|52161769002|libGPTCompat16|5484|5519|0|35|
|52161769002|libswiftObservation|76|76|0|0|
|52161769002|libswiftSynchronization|39|39|0|0|
