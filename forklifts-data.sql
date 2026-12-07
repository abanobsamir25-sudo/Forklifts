-- استيراد الكلاركات من شيت Codes.xlsx (23 كلارك)
-- شغّله بعد forklifts-setup.sql. آمن لإعادة التشغيل (الكود المكرر بيتخطى).
-- ساعات التشغيل وآخر صيانة = 0 لحد ما تدخل القيم الحقيقية من تعديل كل كلارك.
insert into public.forklifts(code,name,type,factory,model,serial,capacity_kg,year) values
('LMFLD001','Diesel forklift 16ton','diesel','F2',null,'D019E02109U',16000,1997),
('LMFLE001','Electrical forklift 2 ton','electric','F3','UFS7250D','UFS02557',2000,2001),
('LMFLE002','Electrical forklift 2 ton','electric','F1','UFS/200DTFVXF615','UFS02537',2000,2001),
('LMFLD002','Forklift 3.2 ton TELESCOPIC','diesel','F2','532-120','1036164',3200,2003),
('LMFLE003','Electrical forklift 2.5 ton','electric','F2','UFS250DTFVRE540','UFS35465/05',2500,2005),
('LMFLE004','Electrical forklift 2 ton','electric','التركيبات','UHS141DTFVRF900','UHS39206/06',2000,2005),
('LMFLD003','Diesel forklift 3 ton','diesel','F2','GDP30TK','B871-B466R04927E',3000,2007),
('LMFLD004','Diesel forklift 3.5 ton','diesel','F2','GDP35TK','B871-B466R04917E',3500,2007),
('LMFLE005','Electrical forklift 2 ton','electric','F3','UFS200DTFVXE525','UFS48941/06S',2000,2007),
('LMFLD005','Diesel forklift 3 ton','diesel','F2','GDP30VXV2445','B875B21296J',3000,2011),
('LMFLD006','Diesel forklift 3ton','diesel','F3',null,'A390B02418R',3000,2017),
('LMFLD007','Diesel forklift 5 ton','diesel','F2','GDP50VXV3664','K813B03038T',5000,2019),
('LMFLD008','Diesel forklift 3ton','diesel','F2 EXT','GPD30MXV2795','A390B03757T',3000,2019),
('LMFLD009','Diesel forklift 3ton','diesel','F1','GPD30MXV2795','A390B03754T',3000,2019),
('LMFLD010','Diesel forklift 3 ton','diesel','F2','GDP30UX','A7S1A03102U',3000,2020),
('LMFLD011','Diesel forklift 3 ton','diesel','F2','GDP30UX','A7S1A04098V',3000,2021),
('LMFLD012','Diesel forklift 3 ton','diesel','F2','GDP30UX','A7S1A04097V',3000,2021),
('LMFLD013','Diesel forklift 3 ton','diesel','F2','GDP30UX','A7S1A05252W',3000,2022),
('LMFLD014','Diesel forklift 3 ton','diesel','F2','GDP30UX','A7S1A05714W',3000,2022),
('LMFLE006','Electrical forklift 3 ton','electric','F2','C3000ET','77836',3000,2023),
('LMFLE007','Electrical forklift 3 ton','electric','F4','C3000ET','77837',3000,2023),
('LMSLE001','SCISSORLIFT Electrical BATTERY','scissor','F2',null,null,null,2023),
('LMSLE002','SCISSORLIFT Electrical BATTERY','scissor','F4',null,null,null,2023)
on conflict (code) do nothing;
